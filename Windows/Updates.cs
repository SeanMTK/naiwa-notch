using System;
using System.IO;
using System.Net.Http;
using System.Diagnostics;
using System.Threading.Tasks;
using System.Text.Json;
using System.Windows;
using Org.BouncyCastle.Crypto.Parameters;
using Org.BouncyCastle.Crypto.Signers;

partial class Room
{
    const string Releases = "https://github.com/xuyanggao81-gif/naiwa-notch/releases";
    const string Feed = "https://xuyanggao81-gif.github.io/naiwa-notch/windows.json";
    const string PublicKey = "ZriJyZoDyrj147ScjLiC7IfvTB3W1gv6CMoeyrScmkU=";
    static readonly HttpClient client = new() { Timeout = TimeSpan.FromMinutes(5), MaxResponseContentBufferSize = 180_000_000 };
    static readonly Version current = Version.Parse(typeof(Room).Assembly.GetName().Version!.ToString(3));
    record Update(string Version, string Signature);
    bool checking;

    static bool Valid(byte[] data, byte[] signature)
    {
        var verifier = new Ed25519Signer();
        verifier.Init(false, new Ed25519PublicKeyParameters(Convert.FromBase64String(PublicKey), 0));
        verifier.BlockUpdate(data, 0, data.Length);
        return verifier.VerifySignature(signature);
    }

    async Task Check(bool manual)
    {
        if (checking) return;
        checking = true;
        try
        {
            var json = await client.GetByteArrayAsync(Feed);
            var sig = await client.GetStringAsync(Feed + ".sig");
            if (!Valid(json, Convert.FromBase64String(sig))) throw new InvalidDataException();
            var update = JsonSerializer.Deserialize<Update>(json)!;
            var version = Version.Parse(update.Version);
            if (version <= current)
            {
                if (manual) MessageBox.Show(this, T("已经是最新版", "You're up to date."), "Naifrog");
                return;
            }
            if (!manual && !prefs.Auto) return;
            if (MessageBox.Show(this, T("下载并安装新版？奶蛙将退出。", "Download and install? Naifrog will close."),
                "Naifrog " + version, MessageBoxButton.YesNo) != MessageBoxResult.Yes) return;
            checkingDownload = true;
            tray.ShowBalloonTip(3000, "Naifrog", T("正在下载更新…", "Downloading update…"), System.Windows.Forms.ToolTipIcon.Info);
            var bytes = await client.GetByteArrayAsync($"{Releases}/download/v{version}/Naifrog-Windows-x64.exe");
            if (!Valid(bytes, Convert.FromBase64String(update.Signature))) throw new InvalidDataException();
            var path = Path.Combine(Directory.CreateTempSubdirectory("Naifrog-").FullName, "Naifrog-Setup.exe");
            await File.WriteAllBytesAsync(path, bytes);
            Process.Start(new ProcessStartInfo(path) { UseShellExecute = true });
            Close();
        }
        catch (Exception)
        {
            if (manual || checkingDownload) MessageBox.Show(this, T("无法获取或验证更新，请稍后重试。", "Could not fetch or verify this update. Try again later."), "Naifrog");
        }
        finally { checking = checkingDownload = false; }
    }
    bool checkingDownload;
}
