using System;
using System.Diagnostics;
using System.Drawing;
using System.IO;
using System.Runtime.InteropServices;
using System.Text;
using System.Text.RegularExpressions;
using System.Threading.Tasks;
using System.Windows.Forms;
using Microsoft.Web.WebView2.Core;
using Microsoft.Web.WebView2.WinForms;

namespace IdleMasterLocalBrowser
{
    public static class NativeLoader
    {
        [DllImport("kernel32", CharSet = CharSet.Unicode, SetLastError = true)]
        private static extern IntPtr LoadLibrary(string fileName);
        public static bool Load(string path) { return LoadLibrary(path) != IntPtr.Zero; }
    }

    public sealed class LocalSession
    {
        public string SessionId;
        public string LoginCookie;
        public string Parental;
        public string SteamId;
        public void Clear() { SessionId = LoginCookie = Parental = SteamId = null; }
    }

    public sealed class LoginForm : Form
    {
        private readonly WebView2 browser;
        private readonly Label status;
        private readonly Label origin;
        private readonly Timer timer;
        private readonly string profileFolder;
        private readonly string readyFile;
        private readonly bool probeOnly;
        private bool checking;
        private bool closing;
        private bool loginControlsReady;
        public LocalSession Session { get; private set; }

        public static bool IsSteamNavigation(string text)
        {
            Uri address;
            if (!Uri.TryCreate(text, UriKind.Absolute, out address)) return false;
            if (address.Scheme != "https" || !address.IsDefaultPort || address.UserInfo.Length != 0) return false;
            string host = address.DnsSafeHost.ToLowerInvariant();
            return host == "steamcommunity.com" || host.EndsWith(".steamcommunity.com") ||
                   host == "steampowered.com" || host.EndsWith(".steampowered.com");
        }

        public LoginForm(string profile, string acknowledgement, bool diagnosticOnly)
        {
            profileFolder = profile;
            readyFile = acknowledgement;
            probeOnly = diagnosticOnly;
            Text = "Idle Master 自动接入 Steam";
            ClientSize = new Size(1040, 790);
            MinimumSize = new Size(850, 650);
            StartPosition = FormStartPosition.CenterScreen;
            Font = new Font("Microsoft YaHei UI", 9);
            if (probeOnly) { Text = "Idle Master 浏览器组件测试"; Opacity = 0; ShowInTaskbar = false; }

            Panel header = new Panel { Dock = DockStyle.Top, Height = 94, BackColor = Color.WhiteSmoke };
            status = new Label { Dock = DockStyle.Top, Height = 48, Padding = new Padding(14, 10, 14, 2),
                Text = "正在打开 Steam。首次扫码或登录后，将自动接入 Idle Master，无需复制 Cookie。" };
            origin = new Label { Dock = DockStyle.Top, Height = 32, Padding = new Padding(14, 4, 14, 2),
                Text = "网站：https://steamcommunity.com" };
            header.Controls.Add(origin);
            header.Controls.Add(status);
            browser = new WebView2 { Dock = DockStyle.Fill };
            Controls.Add(browser);
            Controls.Add(header);

            timer = new Timer { Interval = 2500 };
            timer.Tick += async delegate { await CheckSessionAsync(); };
            Shown += async delegate { WriteState("WindowShown", false); await InitializeAsync(); };
            FormClosing += delegate { closing = true; timer.Stop(); };
        }

        private void WriteState(string stage, bool pageLoaded)
        {
            if (string.IsNullOrEmpty(readyFile)) return;
            try
            {
                // This status record contains no URLs with queries, cookies, account IDs or page content.
                string json = "{\"ProcessId\":" + Process.GetCurrentProcess().Id +
                    ",\"WindowVisible\":" + (Visible ? "true" : "false") +
                    ",\"BrowserReady\":" + (browser.CoreWebView2 != null ? "true" : "false") +
                    ",\"PageLoaded\":" + (pageLoaded ? "true" : "false") +
                    ",\"LoginControlsReady\":" + (loginControlsReady ? "true" : "false") +
                    ",\"Stage\":\"" + stage + "\"}";
                File.WriteAllText(readyFile, json, Encoding.UTF8);
            }
            catch { }
        }

        private async Task InitializeAsync()
        {
            try
            {
                var environment = await CoreWebView2Environment.CreateAsync(null, profileFolder, null);
                if (closing) return;
                await browser.EnsureCoreWebView2Async(environment);
                if (closing) return;
                browser.CoreWebView2.Settings.IsPasswordAutosaveEnabled = false;
                browser.CoreWebView2.Settings.IsWebMessageEnabled = false;
                browser.CoreWebView2.NavigationStarting += delegate(object sender, CoreWebView2NavigationStartingEventArgs e)
                {
                    if (!IsSteamNavigation(e.Uri))
                    {
                        e.Cancel = true;
                        status.Text = "本窗口仅用于 Steam 登录，已停止打开其他网站。";
                    }
                };
                browser.CoreWebView2.NewWindowRequested += delegate(object sender, CoreWebView2NewWindowRequestedEventArgs e)
                {
                    e.Handled = true;
                    if (IsSteamNavigation(e.Uri)) browser.CoreWebView2.Navigate(e.Uri);
                };
                browser.CoreWebView2.SourceChanged += delegate
                {
                    Uri location;
                    if (Uri.TryCreate(browser.CoreWebView2.Source, UriKind.Absolute, out location))
                        origin.Text = "网站：" + location.GetLeftPart(UriPartial.Authority);
                };
                browser.CoreWebView2.NavigationCompleted += async delegate(object sender, CoreWebView2NavigationCompletedEventArgs e)
                {
                    if (closing) return;
                    if (e.IsSuccess)
                    {
                        status.Text = "请在 Steam 页面扫码或登录；登录成功后，本机工具会自动完成衔接。";
                        WriteState("SteamPageLoaded", true);
                        if (probeOnly)
                        {
                            await Task.Delay(3000);
                            if (closing) return;
                            try
                            {
                                string ready = await browser.CoreWebView2.ExecuteScriptAsync("!!document.querySelector('input[type=password]')");
                                loginControlsReady = ready == "true";
                            }
                            catch { }
                            WriteState("SteamLoginPageProbed", true);
                            Close();
                            return;
                        }
                        await CheckSessionAsync();
                    }
                    else
                    {
                        status.Text = "Steam 页面未能加载。请检查 Steam 社区连接，重新打开本工具。";
                        WriteState("SteamPageLoadFailed", false);
                        if (probeOnly) Close();
                    }
                };
                WriteState("BrowserInitialized", false);
                timer.Start();
                browser.CoreWebView2.Navigate(probeOnly ? "https://steamcommunity.com/login/home/" : "https://steamcommunity.com/my/badges/?l=english");
            }
            catch
            {
                status.Text = "浏览器初始化失败。请检查微软 WebView2 运行时。";
                WriteState("BrowserInitializationFailed", false);
                if (probeOnly) Close();
            }
        }

        private async Task CheckSessionAsync()
        {
            // Diagnostic runs never query cookies, including an existing profile's cookies.
            if (probeOnly || checking || closing || browser.CoreWebView2 == null) return;
            Uri address;
            if (!Uri.TryCreate(browser.CoreWebView2.Source, UriKind.Absolute, out address) ||
                address.Scheme != "https" || address.DnsSafeHost != "steamcommunity.com" || !address.IsDefaultPort) return;
            checking = true;
            try
            {
                // Query only this tool's own profile and the Steam Community origin.
                var cookies = await browser.CoreWebView2.CookieManager.GetCookiesAsync("https://steamcommunity.com/");
                if (closing) return;
                string session = null, login = null, parental = "";
                foreach (var cookie in cookies)
                {
                    if (cookie.Name == "sessionid") session = cookie.Value;
                    else if (cookie.Name == "steamLoginSecure") login = cookie.Value;
                    else if (cookie.Name == "steamparental") parental = cookie.Value;
                }
                if (string.IsNullOrEmpty(session) || string.IsNullOrEmpty(login)) return;
                Match match = Regex.Match(login, @"^(\d{17})(?:%7[cC]%7[cC]|\|\|).+$");
                if (!match.Success) return;
                string account = match.Groups[1].Value;
                // The DOM query returns a boolean only; it never inspects password or code input fields.
                string verified = await browser.CoreWebView2.ExecuteScriptAsync(
                    "!!document.getElementById('account_pulldown') && String(window.g_steamID || '') === '" + account + "'");
                if (closing || verified != "true") return;
                Session = new LocalSession { SessionId = session, LoginCookie = login, Parental = parental, SteamId = account };
                timer.Stop();
                status.Text = "Steam 已确认登录，正在自动衔接 Idle Master……";
                WriteState("SteamAuthenticated", true);
                DialogResult = DialogResult.OK;
                Close();
            }
            catch
            {
                // A navigation can dispose a previous page. Wait for the next timer tick without logging data.
            }
            finally { checking = false; }
        }

        protected override void Dispose(bool disposing)
        {
            if (disposing) { closing = true; timer.Stop(); timer.Dispose(); }
            base.Dispose(disposing);
        }
    }
}
