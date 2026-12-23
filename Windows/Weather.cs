using System;
using System.IO;
using System.Windows.Media;
using System.Globalization;
using System.Linq;
using System.Text.Json;
using System.Threading.Tasks;
using System.Windows;
using System.Windows.Controls;

record City(string Name, double Lat, double Lon);
record Forecast(DateTime Saved, double Temp, int Sky, bool Night, string Hours, DateTime? Sunrise = null, DateTime? Sunset = null);

partial class Preferences
{
    public bool Rain { get; set; }
    public double RainVolume { get; set; } = .45;
    public bool HintShown { get; set; }
    public City? City { get; set; }
    public Forecast? Weather { get; set; }
    public string Mode { get; set; } = "auto";
}

partial class Room
{
    DateTime weatherAt;
    bool fetching;
    TextBlock? weatherText;
    bool forecastVisible;
    MediaPlayer? rain;
    double gain;
    DateTime rainTick;
    static string Sunlight(DateTime at, DateTime rise, DateTime set) =>
        Math.Abs((at - rise).TotalMinutes) <= 45 ? "a" : Math.Abs((at - set).TotalMinutes) <= 45 ? "e" :
            at < rise || at > set ? "n" : "d";
    string WeatherImage()
    {
        var local = DateTime.Now;
        string light = Sunlight(local, local.Date.AddHours(6), local.Date.AddHours(18));
        if (prefs.Mode != "auto") return Theme + (prefs.Mode switch { "night" => "sky0n", "rain" => "sky2d", _ => "sky0d" });
        if (prefs.Weather is not { } w || Now - w.Saved > TimeSpan.FromDays(1)) return Theme + "sky0" + light;
        if (w.Sunrise is DateTime rise && w.Sunset is DateTime set) light = Sunlight(Now, rise, set);
        else light = w.Night ? "n" : "d";
        return Theme + "sky" + w.Sky + light;
    }
    void StopRain()
    {
        rain?.Close();
        rain = null;
        gain = 0;
    }
    void RainTick(string key)
    {
        if (testing) return;
        double target = prefs.Rain && (key.Contains("sky2") || key.Contains("sky4")) ? Math.Clamp(prefs.RainVolume, 0, 1) : 0;
        if (target == 0 && rain == null) return;
        if (rain == null)
        {
            var player = new MediaPlayer { Volume = 0 };
            player.MediaEnded += (_, _) => { if (rain == player) { player.Position = TimeSpan.Zero; player.Play(); } };
            player.Open(new Uri(Path.ChangeExtension(Asset("rain"), "wav")));
            player.Play();
            rain = player;
        }
        double dt = Math.Clamp((Now - rainTick).TotalSeconds, .01, .25);
        rainTick = Now;
        gain += Math.Clamp(target - gain, -dt / 1.2, dt / 1.5);
        rain.Volume = Math.Pow(gain, 1.35) * .55;
        if (gain < .001 && target == 0) StopRain();
    }
    int lastSkyFrame = -1;
    string? lastPose;
    void UpdateBackdrop()
    {
        string key = WeatherImage();
        RainTick(key);
        if (page != "home" || backdrop == null || weatherLayer == null) return;
        if (key != skyKey) { skyKey = key; backdrop.Source = Load(key); lastSkyFrame = -1; }
        double t = Now.TimeOfDay.TotalSeconds;
        int i = SystemParameters.ClientAreaAnimation ? (int)(t * (key[^2] >= '2' ? 8 : 2)) % 24 : 0;
        if (lastSkyFrame != i) { lastSkyFrame = i; weatherLayer.Source = i == 0 ? null : Load(key + "-" + i); }
        if (Away || busy || confirm || alert != null || question >= 0) { lastPose = null; return; }
        string? pose = asleep ? "sleep" + ((int)(t * 10) % Count("sleep")) : playing == true ?
            "beat" + ((int)(t * 104 / 60 * 14) % 56) : playing == false ? "paused" : null;
        if (pose != lastPose) { lastPose = pose; overlay.Source = pose == null ? null : Load(Theme + pose); }
    }

    void WindowHint()
    {
        if (prefs.City == null && prefs.HintShown || prefs.City != null && !forecastVisible) return;
        bool prompt = prefs.City == null;
        string text = prompt ? T("想看窗外天气？去设置选城市", "Choose a city in Settings") : Conditions();
        var box = Box("room.window");
        var r = new Rect(box.Right - 4, Math.Max(5, box.Y + box.Height / 2 - 22), prompt ? 173 : 252, 44);
        var hint = Pill(body, r, text, () => { if (prompt) Open("weather"); else { forecastVisible = false; Open("home"); } }, false, 10);
        hint.ToolTip = text;
        if (prompt) Pill(body, new Rect(r.Right - 8, r.Y - 4, 16, 16), "×", () => { prefs.HintShown = true; Changed(); });
    }

    static int Sky(int code) => code switch
    {
        >= 95 => 4,
        >= 71 and <= 77 or 85 or 86 => 3,
        >= 51 and <= 67 or >= 80 and <= 82 => 2,
        2 or 3 or 45 or 48 => 1,
        _ => 0
    };

    static Forecast Decode(JsonElement data)
    {
        var cur = data.GetProperty("current");
        var hourly = data.GetProperty("hourly");
        var temps = hourly.GetProperty("temperature_2m");
        var stamp = cur.GetProperty("time").GetString()!;
        var hours = hourly.GetProperty("time").EnumerateArray().Select((t, i) => (time: t.GetString()!, i))
            .Where(h => string.CompareOrdinal(h.time, stamp) > 0).Take(5)
            .Select(h => $"{h.time.Substring(11, 5)}  {temps[h.i].GetDouble():0}°");
        DateTime? Solar(string name)
        {
            if (!data.TryGetProperty("daily", out var daily) || !daily.TryGetProperty(name, out var items) ||
                !data.TryGetProperty("utc_offset_seconds", out var offset) ||
                !DateTime.TryParse(items[0].GetString(), CultureInfo.InvariantCulture, DateTimeStyles.None, out var time)) return null;
            return DateTime.SpecifyKind(time.AddSeconds(-offset.GetInt32()), DateTimeKind.Utc);
        }
        return new Forecast(Now, cur.GetProperty("temperature_2m").GetDouble(),
            Sky(cur.GetProperty("weather_code").GetInt32()), cur.GetProperty("is_day").GetInt32() == 0, string.Join("   ", hours), Solar("sunrise"), Solar("sunset"));
    }

    string Conditions()
    {
        if (prefs.City == null) return T("搜索城市查看实时天气", "Search for a city to get the forecast");
        if (prefs.Weather is not { } w) return prefs.City.Name;
        var sky = new[] { T("晴", "Clear"), T("多云", "Cloudy"), T("雨", "Rain"), T("雪", "Snow"), T("雷雨", "Storm") };
        return $"{prefs.City.Name}   {w.Temp:0}°C   {sky[w.Sky]}    {w.Saved.ToLocalTime():MM/dd HH:mm}\n{w.Hours}";
    }

    async Task RefreshWeather()
    {
        if (fetching || prefs.City is not { } city) return;
        fetching = true;
        try
        {
            string url = FormattableString.Invariant($"https://api.open-meteo.com/v1/forecast?latitude={city.Lat}&longitude={city.Lon}&current=temperature_2m,weather_code,is_day&hourly=temperature_2m&daily=sunrise,sunset&timezone=auto&forecast_days=2");
            using var doc = JsonDocument.Parse(await client.GetStringAsync(url).WaitAsync(TimeSpan.FromSeconds(15)));
            if (prefs.City != city) return;
            prefs.Weather = Decode(doc.RootElement);
            Save();
            weatherAt = Now.AddMinutes(45);
            if (weatherText != null) weatherText.Text = Conditions();
            if (page == "home" && forecastVisible && !busy && !confirm && stage == null) Open("home");
        }
        catch (Exception)
        {
            weatherAt = Now.AddMinutes(5);
            if (weatherText != null) weatherText.Text = Conditions() + T(" · 离线", " · offline");
        }
        finally { fetching = false; }
    }

    void WeatherPane()
    {
        Caption(pane, new Rect(12, 7, 160, 23), T("天气城市", "Weather city"), 13, true);
        Place(pane, new Border { Background = Line }, new Rect(228, 10, 1.5, 184));
        var query = Field(pane, new Rect(12, 35, 156, 24), prefs.City?.Name.Split(',')[0] ?? "", T("输入城市名", "City name"), 80);
        var choices = new StackPanel();
        Place(pane, new ScrollViewer { Content = choices, VerticalScrollBarVisibility = ScrollBarVisibility.Auto }, new Rect(10, 65, 210, 91));
        async Task Search()
        {
            var name = query.Text.Trim();
            if (name.Length == 0) return;
            choices.Children.Clear();
            if (weatherText != null) weatherText.Text = "…";
            try
            {
                var url = "https://geocoding-api.open-meteo.com/v1/search?count=3&language=" + T("zh", "en") + "&name=" + Uri.EscapeDataString(name);
                using var doc = JsonDocument.Parse(await client.GetStringAsync(url).WaitAsync(TimeSpan.FromSeconds(12)));
                if (!doc.RootElement.TryGetProperty("results", out var cities))
                {
                    choices.Children.Add(LabelOf(T("没有匹配城市", "No matches"))); return;
                }
                foreach (var c in cities.EnumerateArray())
                {
                    string Part(string key) => c.TryGetProperty(key, out var part) ? part.GetString()! : "";
                    var city = new City(string.Join(", ", new[] { Part("name"), Part("admin1"), Part("country") }.Where(s => s != "").Distinct()),
                        c.GetProperty("latitude").GetDouble(), c.GetProperty("longitude").GetDouble());
                    ButtonOn(choices, city.Name, () =>
                    {
                        prefs.City = city; prefs.Mode = "auto"; prefs.Weather = null;
                        weatherAt = default; Save(); Open("weather"); _ = RefreshWeather();
                    });
                }
            }
            catch { choices.Children.Add(LabelOf(T("暂时无法搜索", "Search unavailable"))); }
        }
        Pill(pane, new Rect(174, 35, 44, 24), T("搜索", "Find"), async () => await Search(), true);
        query.KeyDown += async (_, e) => { if (e.Key == System.Windows.Input.Key.Enter) await Search(); };
        Pill(pane, new Rect(178, 8, 40, 20), T("清除", "Clear"), () => { prefs.City = null; prefs.Weather = null; Changed(); });
        weatherText = Caption(pane, new Rect(12, 155, 206, 28), Conditions().Split('\n')[0], 10, false, Subtle);
        Pill(pane, new Rect(12, 180, 48, 18), T("刷新", "Retry"), async () => await RefreshWeather(), false, 10);
        Caption(pane, new Rect(68, 179, 153, 20), "Open-Meteo", 10, false, Subtle);
        Caption(pane, new Rect(239, 7, 168, 23), T("窗外氛围", "Window scene"), 13, true);
        int i = 0;
        foreach (var (key, title) in new[]{("auto",T("跟随实时天气","Live Weather")),("sun",T("始终晴天","Sunny")),
            ("rain",T("雨天氛围","Rainy")),("night",T("夜晚氛围","Night"))})
        {
            Pill(pane, new Rect(239 + i % 2 * 89, 34 + i / 2 * 28, 83, 23), title, () => { prefs.Mode = key; Changed(); }, prefs.Mode == key, 10.5);
            i++;
        }
        Switch(pane, 239, 104, T("雨声白噪音", "Rain sound"), prefs.Rain, v => prefs.Rain = v, 173);
        // Use the Mac 5 pt track and 11 pt thumb over the native range input.
        var accent = prefs.Rain ? Gold : Subtle;
        var track = new Rect(248, 138, 113, 5);
        var radius = new CornerRadius(prefs.Dark ? 2.5 : 0);
        Place(pane, new Border { Background = prefs.Dark ? Line : Card, BorderBrush = Line,
            BorderThickness = new Thickness(prefs.Dark ? 0 : 1), CornerRadius = radius }, track);
        var fill = Place(pane, new Border { Background = accent, CornerRadius = radius }, track);
        var thumb = Place(pane, new System.Windows.Shapes.Ellipse { Stroke = ColorOf(prefs.Dark ? 0x161513u : 0x221F1Au),
            StrokeThickness = 1.5, Fill = prefs.Dark ? accent : Card }, new Rect(0, 135, 11, 11));
        var slider = Place(pane, new Slider { Minimum = 0, Maximum = 1, Value = prefs.RainVolume, Opacity = 0,
            SmallChange = .01, LargeChange = .1, IsMoveToPointEnabled = true, Cursor = System.Windows.Input.Cursors.Hand },
            new Rect(242, 131, 125, 20));
        System.Windows.Automation.AutomationProperties.SetName(slider, T("雨声白噪音音量", "Rain ambience volume"));
        var percent = Caption(pane, new Rect(373, 129, 40, 20), "", 10);
        void DisplayVolume()
        {
            fill.Width = track.Width * slider.Value;
            Canvas.SetLeft(thumb, track.X + fill.Width - 5.5);
            percent.Text = slider.Value.ToString("0%");
        }
        DisplayVolume();
        slider.ValueChanged += (_, _) => { prefs.RainVolume = slider.Value; DisplayVolume(); Save(); };
        Caption(pane, new Rect(239, 156, 174, 23), T("仅在下雨或雷雨时播放", "Only during rain or storms"), 10, false, Subtle);
    }
}
