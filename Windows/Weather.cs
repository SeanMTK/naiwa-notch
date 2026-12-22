using System;
using System.Globalization;
using System.Linq;
using System.Text.Json;
using System.Threading.Tasks;
using System.Windows;
using System.Windows.Controls;

record City(string Name, double Lat, double Lon);
record Forecast(DateTime Saved, double Temp, int Sky, bool Night, string Hours);

partial class Preferences
{
    public City? City { get; set; }
    public Forecast? Weather { get; set; }
    public string Mode { get; set; } = "auto";
}

partial class Room
{
    DateTime weatherAt;
    bool fetching;
    readonly TextBlock weatherText = new();
    string WeatherImage() => prefs.Mode switch
    {
        "sun" => Theme + "sky0d",
        "rain" => Theme + "sky2d",
        "night" => Theme + "sky0n",
        _ when prefs.Weather is { } w && Now - w.Saved < TimeSpan.FromDays(1) =>
            Theme + "sky" + w.Sky + (w.Night ? "n" : "d"),
        _ => Theme
    };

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
        return new Forecast(Now, cur.GetProperty("temperature_2m").GetDouble(),
            Sky(cur.GetProperty("weather_code").GetInt32()), cur.GetProperty("is_day").GetInt32() == 0, string.Join("    ", hours));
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
            string url = FormattableString.Invariant($"https://api.open-meteo.com/v1/forecast?latitude={city.Lat}&longitude={city.Lon}&current=temperature_2m,weather_code,is_day&hourly=temperature_2m&timezone=auto&forecast_days=2");
            using var doc = JsonDocument.Parse(await client.GetStringAsync(url).WaitAsync(TimeSpan.FromSeconds(15)));
            if (prefs.City != city) return;
            prefs.Weather = Decode(doc.RootElement);
            Save();
            weatherAt = Now.AddMinutes(45);
            weatherText.Text = Conditions();
            if (page == "home" && !busy && !confirm && stage == null) Open("home");
        }
        catch (Exception)
        {
            weatherAt = Now.AddMinutes(5);
            weatherText.Text = Conditions() + T(" · 离线", " · offline");
        }
        finally { fetching = false; }
    }

    void WeatherPane()
    {
        var row = Row();
        var query = new TextBox { Width = 195, MaxLength = 80, Padding = new Thickness(4), Text = prefs.City?.Name.Split(',')[0] ?? "" };
        row.Children.Add(query);
        var choices = new StackPanel();
        async Task Search()
        {
            var name = query.Text.Trim();
            if (name.Length == 0) return;
            choices.Children.Clear();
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
        ButtonOn(row, T("搜索", "Search"), async () => await Search());
        query.KeyDown += async (_, e) => { if (e.Key == System.Windows.Input.Key.Enter) await Search(); };
        ButtonOn(row, T("刷新", "Refresh"), async () => await RefreshWeather());
        ButtonOn(row, T("清除城市", "Clear"), () => { prefs.City = null; prefs.Weather = null; Save(); Open("weather"); });
        stack.Children.Add(choices);
        if (weatherText.Parent is Panel old) old.Children.Remove(weatherText);
        weatherText.Foreground = Ink;
        weatherText.Text = Conditions();
        Row().Children.Add(weatherText);
        var modes = Row();
        foreach (var (key, title) in new[] { ("auto", T("实时", "Live")), ("sun", T("晴", "Sun")), ("rain", T("雨", "Rain")), ("night", T("夜", "Night")) })
            ButtonOn(modes, (prefs.Mode == key ? "✓ " : "") + title, () => { prefs.Mode = key; Save(); Open("home"); });
        Row().Children.Add(LabelOf(T("天气数据来自 Open-Meteo · 仅发送搜索词和所选城市坐标", "Open-Meteo · Only search text and selected coordinates are sent")));
    }
}
