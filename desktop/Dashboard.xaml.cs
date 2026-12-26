using System;
using System.IO;


using System.Linq;
using System.Net.Http;
using System.Net.Http.Json;
using System.Text;
using System.Text.Json;
using System.Threading;
using System.Threading.Tasks;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Media;
using System.Windows.Threading;
using System.Windows.Media.Animation;
using System.Security.Cryptography;
using Microsoft.Win32;
using Forms = System.Windows.Forms;

record Account(string url, string email, string token, int uid)
{
    public string Key => Convert.ToHexString(SHA256.HashData(Encoding.UTF8.GetBytes($"{url}|{uid}|{email}")));
}
public partial class Dashboard : Window
{
    static readonly string root = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), "ScreenTracker");
    readonly string dataRoot;
    string FileAt(string name) => Path.Combine(dataRoot, name);
    static readonly HttpClient client = new(new HttpClientHandler { AllowAutoRedirect = false }) { Timeout = TimeSpan.FromSeconds(20) };
    const string RunKey = @"Software\Microsoft\Windows\CurrentVersion\Run";
    readonly Forms.NotifyIcon tray = new() { Icon = LoadTrayIcon(), Text = "ScreenTracker" };
    static System.Drawing.Icon LoadTrayIcon()
    {
        using var s = typeof(Dashboard).Assembly.GetManifestResourceStream("ScreenTracker.app.ico");
        if (s == null) return System.Drawing.SystemIcons.Application;
        return new System.Drawing.Icon(s, Forms.SystemInformation.SmallIconSize);
    }
    static ImageSource? LoadWindowIcon()
    {
        using var s = typeof(Dashboard).Assembly.GetManifestResourceStream("ScreenTracker.app.ico");
        if (s == null) return null;
        var ms = new MemoryStream();
        s.CopyTo(ms);
        ms.Position = 0;
        var decoder = System.Windows.Media.Imaging.BitmapDecoder.Create(ms, System.Windows.Media.Imaging.BitmapCreateOptions.PreservePixelFormat, System.Windows.Media.Imaging.BitmapCacheOption.OnLoad);
        return decoder.Frames.OrderByDescending(f => f.PixelWidth).FirstOrDefault();
    }
    readonly DispatcherTimer timer = new() { Interval = TimeSpan.FromSeconds(1) };

    Account? user;
    Store db;
    bool exit, syncing;
    DateTime end = DateTime.Today;
    bool live = true;
    long tick = Environment.TickCount64;
    DateTime retry = DateTime.MinValue;
    string status = "", active = "";

    static string Day(DateTime date) => date.ToString("yyyy-MM-dd", System.Globalization.CultureInfo.InvariantCulture);
    static string Duration(int s) => s < 60 ? $"{s}s" : $"{s / 3600}h {s / 60 % 60:00}m {s % 60:00}s";
    [STAThread]
    public static void Main(string[] args)
    {
        using var mutex = new Mutex(true, @"Local\ScreenTracker-Windows-v1", out bool first);
        using var signal = new EventWaitHandle(false, EventResetMode.AutoReset, @"Local\ScreenTracker-Open-v1");
        if (!first) { signal.Set(); return; }
        var app = new Application { ShutdownMode = ShutdownMode.OnExplicitShutdown };
        Directory.CreateDirectory(root);
        try
        {
            var window = new Dashboard();
            var listener = ThreadPool.RegisterWaitForSingleObject(signal, (_, _) => window.Dispatcher.InvokeAsync(window.Reveal), null, -1, false);
            if (!args.Contains("--tray")) window.Reveal();
            app.Run(); listener.Unregister(null);
        }
        catch (Exception e) { MessageBox.Show("ScreenTracker stopped: " + e.Message); }
    }
    public Dashboard() : this(root) {}
    public Dashboard(string folder)
    {
        dataRoot=folder;
        InitializeComponent();
        Icon = LoadWindowIcon();
        ApplyTheme(File.Exists(FileAt("dark")));
        Width = Math.Min(Width,SystemParameters.WorkArea.Width);
        Height = Math.Min(Height,SystemParameters.WorkArea.Height);
        DeviceName.Text = Environment.MachineName;
        DataFolder.Text = dataRoot;
        VersionLabel.Text = $"Windows desktop   ·   Version {typeof(Dashboard).Assembly.GetName().Version?.ToString(3)}";
        if(File.Exists(FileAt("server"))) server=File.ReadAllText(FileAt("server")).Trim();
        if (File.Exists(FileAt("session")))
        {
            user = JsonSerializer.Deserialize<Account>(ProtectedData.Unprotect(File.ReadAllBytes(FileAt("session")), null, DataProtectionScope.CurrentUser));
        }
        db = Open(user);
        using (var k = Registry.CurrentUser.OpenSubKey(RunKey)) Startup.IsChecked = k?.GetValue("ScreenTracker") != null;



        var menu = new Forms.ContextMenuStrip();
        menu.Items.Add("Open ScreenTracker", null, (_, _) => Reveal());

        menu.Items.Add("Exit", null, (_, _) => { exit = true; timer.Stop(); tray.Dispose(); db.Dispose(); Application.Current.Shutdown(); });
        tray.BalloonTipClicked+=(_,_)=>{Reveal();ShowPage("Dashboard");};
        tray.ContextMenuStrip = menu; tray.DoubleClick += (_, _) => Reveal(); tray.Visible = true;
        Closing += (_, e) => { if (!exit) { e.Cancel = true; Password.Clear(); Hide(); } };
        ProfileView(); ShowPage("Dashboard");
        timer.Tick += (_, _) => Sample(); timer.Start();
    }
    Store Open(Account? account) => new(FileAt((account?.Key ?? "local") + ".sqlite"));
    void Reveal() {
        live=true; custom=false; rangeDays=1; RangeText.Text="Day";
        WindowState=WindowState.Maximized;
        Show(); ShowPage("Dashboard"); Activate();
    }
    void StartToggle(object sender, RoutedEventArgs e)
    {
        using var k = Registry.CurrentUser.CreateSubKey(RunKey);
        if (Startup.IsChecked == true) k.SetValue("ScreenTracker", $"\"{Environment.ProcessPath}\" --tray"); else k.DeleteValue("ScreenTracker", false);
    }


    void Sample()
    {
        var now = Environment.TickCount64; var delta = now - tick;
        if (delta < 1000) return;
        tick = delta > 3000 ? now : tick + delta / 1000 * 1000;


        try
        {
            var names = OpenWindows.Current((name,process)=>{
                db.ResolveRule(name,process);
                AppIcons.Observe(name,process);
            });
            active = names.Count == 0 ? "No open apps" : $"{names.Count} open · {string.Join(", ", names.Select(Label))}";
            if (delta <= 3000 && names.Count>0){
                var day=Day(DateTime.Now);
                db.Sample(names,day,(int)(delta/1000));
                CheckReminders(names,day);
            }
            if (IsVisible && WindowState != WindowState.Minimized) Draw();
            if (user != null && !syncing && DateTime.UtcNow >= retry) _ = Sync(user, db);
        }
        catch (Exception e) { Status.Text = "Local storage error: " + e.Message; tray.Text = "ScreenTracker • storage error"; }
    }
    void Draw()
    {


        if(AccountPage.Visibility==Visibility.Visible)
            SyncInfo.Text=user==null?"Activity is saved locally on this PC.":$"{status} · {db.Pending()} records pending";
        if(Overview.Visibility!=Visibility.Visible)return;
        if (live) end = DateTime.Today;
        var start = end.AddDays(1 - rangeDays);
        DateLabel.Text = start == end ? end.ToString("ddd, d MMM yyyy") : $"{start:d MMM} – {end:d MMM yyyy}";
        var apps = db.Stats(Day(start), Day(end)); var total = db.Elapsed(Day(start), Day(end));
        Total.Text = Duration(total); Active.Text = "Now  ·  " + active;
        Status.Text = user == null ? "Local only  ·  Sign in to sync" : $"{status}  ·  {db.Pending()} pending";
        // Earlier Explorer samples cannot distinguish shell windows from folders.
        foreach(var key in apps.Keys.Where(k=>OpenWindows.AppName(k,"")==null).ToArray()) apps.Remove(key);
        RenderUsage(apps,total);
    }
    int rangeDays=1;
    bool custom;
    static void Enter(UIElement view){
        if(!SystemParameters.ClientAreaAnimation)return;
        var duration=TimeSpan.FromMilliseconds(190);
        var ease=new CubicEase{EasingMode=EasingMode.EaseOut};
        var shift=new TranslateTransform();
        view.RenderTransform=shift;
        shift.BeginAnimation(TranslateTransform.YProperty,new DoubleAnimation(8,0,duration){EasingFunction=ease,FillBehavior=FillBehavior.Stop});
        view.BeginAnimation(OpacityProperty,new DoubleAnimation(0,1,duration){EasingFunction=ease,FillBehavior=FillBehavior.Stop});
    }
    void CancelDates(object sender,RoutedEventArgs e)=>DateEditor.Visibility=Visibility.Collapsed;
    void ApplyDates(object sender,RoutedEventArgs e){
        var from=FromDate.SelectedDate;
        var to=ToDate.SelectedDate??from;
        if(from==null||to<from||to>DateTime.Today||from<new DateTime(2000,1,1)){
            DateError.Text="Choose a start date and an end date between the start and today.";return;
        }
        rangeDays=(to!.Value-from.Value).Days+1;
        end=to.Value; live=false;custom=true;RangeText.Text="Custom";
        RefreshPeriod();
    }
    void RefreshPeriod(){
        DateEditor.Visibility=Visibility.Collapsed;
        Draw();Enter(Total);Enter(DateLabel);
    }
    void OpenRange(object sender,RoutedEventArgs e)
    {
        foreach(Button option in Periods.Children)
            option.SetResourceReference(BackgroundProperty, (string)option.Tag==(custom?"0":rangeDays.ToString()) ? "Tint" : "MenuFill");
        RangePopup.IsOpen=true;Enter(RangeMenu);
    }
    void RangeKey(object sender,System.Windows.Input.KeyEventArgs e)
    {
        if(e.Key==System.Windows.Input.Key.Escape){RangePopup.IsOpen=false;Span.Focus();e.Handled=true;}
    }
    void PickRange(object sender,RoutedEventArgs e)
    {
        var option=(Button)sender;
        RangePopup.IsOpen=false;
        Span.Focus();
        int count=int.Parse((string)option.Tag);
        if(count==0){
            FromDate.DisplayDateStart=ToDate.DisplayDateStart=new DateTime(2000,1,1);
            FromDate.DisplayDateEnd=ToDate.DisplayDateEnd=DateTime.Today;
            FromDate.SelectedDate=custom?end.AddDays(1-rangeDays):end;
            ToDate.SelectedDate=custom&&rangeDays>1?end:null;
            DateError.Text="";
            DateEditor.Visibility=Visibility.Visible;Enter(DateEditor);return;
        }
        custom=false;rangeDays=count;
        RangeText.Text=(string)option.Content;
        RefreshPeriod();
    }
    void Prev(object s, RoutedEventArgs e) {
        if(end.AddDays(1-rangeDays)<=new DateTime(2000,1,1))return;
        end=end.AddDays(-1);live=false;RefreshPeriod();
    }
    void Next(object s, RoutedEventArgs e) { if (end < DateTime.Today) end=end.AddDays(1);live=!custom&&end==DateTime.Today;RefreshPeriod(); }
    void Today(object s, RoutedEventArgs e) { live=true;custom=false;rangeDays=1;RangeText.Text="Day";RefreshPeriod(); }
    string server = "https://nextsteppt.online/screentracker/index.php";
    void Navigate(object sender,RoutedEventArgs e)=>ShowPage((string)((Button)sender).Tag);
    void AccountClick(object sender,RoutedEventArgs e)=>ShowPage(user==null?"login":"Profile");
    void SwitchMode(object sender,RoutedEventArgs e)=>ShowPage((string)((Button)sender).Tag);
    void ShowPage(string page)
    {
        bool auth=page is "login" or "register", create=page=="register";
        Password.Clear(); Error.Text=Saved.Text=""; Include.IsChecked=false;
        TitleText.Text=auth?(create?"Create account":"Sign in"):page;
        foreach(Button b in Navigation.Children){
            if((string)b.Tag==(auth?"Profile":page)) b.SetResourceReference(BackgroundProperty,"Tint");
            else b.ClearValue(BackgroundProperty);
        }
        Overview.Visibility=page=="Dashboard"?Visibility.Visible:Visibility.Collapsed;
        ReminderPage.Visibility=page=="Break reminders"?Visibility.Visible:Visibility.Collapsed;
        if(page=="Break reminders")LoadReminders();
        Preferences.Visibility=page=="Settings"?Visibility.Visible:Visibility.Collapsed;
        AccountPage.Visibility=page=="Profile"?Visibility.Visible:Visibility.Collapsed;
        AboutPage.Visibility=page=="About"?Visibility.Visible:Visibility.Collapsed;
        Login.Visibility=auth?Visibility.Visible:Visibility.Collapsed;
        AccountButton.Visibility=auth||page=="Profile"?Visibility.Collapsed:Visibility.Visible;
        Url.Text=user?.url??server;
        if(auth){
            AuthIntro.Text=create?"Create your ScreenTracker account":"Welcome back";
            Endpoint.Text="Account server  ·  "+server;
            Hint.Visibility=create?Visibility.Visible:Visibility.Collapsed;
            Submit.Content=TitleText.Text; Submit.Tag=page;
            Alternative.Content=create?"Already have an account? Sign in":"New to ScreenTracker? Create account";
            Alternative.Tag=create?"login":"register";
            Email.Focus();
        }
        DateEditor.Visibility=Visibility.Collapsed;Scroll.ScrollToTop();Draw();Enter(Scroll);
    }
    static string ValidateServer(string value){
        if(!Uri.TryCreate(value.Trim(),UriKind.Absolute,out var uri)||uri.Host.Length==0||uri.UserInfo.Length!=0||uri.Fragment.Length!=0||
           (uri.Scheme!="https"&&!(uri.IsLoopback&&uri.Scheme=="http")))
            throw new InvalidOperationException("Enter an HTTPS address or a local HTTP address.");
        return uri.AbsoluteUri;
    }
    void SaveServer(object sender,RoutedEventArgs e){
        if(user!=null)return;
        try{
            var address=ValidateServer(Url.Text);
            File.WriteAllText(FileAt("server"),address);
            server=Url.Text=address;ServerInfo.Text=address;
            Saved.Text="Address saved. Sign in to connect.";
        }catch(Exception ex){Saved.Text=ex.Message;}
    }
    void ProfileView()
    {
        Alert.Visibility=Visibility.Collapsed;
        bool guest=user==null;
        Guest.Visibility=guest?Visibility.Visible:Visibility.Collapsed;
        Logout.Visibility=guest?Visibility.Collapsed:Visibility.Visible;
        AccountButton.Content=guest?"Sign in":"My profile";
        Profile.Text=Identity.Text=user?.email??"Local profile";
        Identity.ToolTip=Identity.Text;
        ProfileNote.Text=guest?"Sign in to sync your activity, or continue using this PC offline.":"Signing out switches to local tracking. Pending uploads resume when you sign back in.";
        AccountMessage.Text="";Email.Clear();
        ServerInfo.Text=user?.url??server;
        Url.IsEnabled=Save.IsEnabled=guest;
        ServerNote.Text=guest?"ScreenTracker uses the hosted server by default. Change this address only if you run your own server.":"Sign out before changing servers. Each server has its own accounts.";
        status="Waiting for upload";retry=DateTime.MinValue;
    }
    static async Task<JsonElement> Post(string url, object body)
    {
        using var response = await client.PostAsJsonAsync(url, body);
        var data = await response.Content.ReadFromJsonAsync<JsonElement>();
        if (data.TryGetProperty("error", out var error)) throw new InvalidOperationException(error.GetString());
        response.EnsureSuccessStatusCode(); return data;
    }
    async void Auth(object sender, RoutedEventArgs e)
    {
        Error.Text = ""; Panel.IsEnabled = false;
        try
        {
            var url=ValidateServer(server); var email = Email.Text.Trim().ToLowerInvariant();
            if(!System.Net.Mail.MailAddress.TryCreate(email,out _) || Password.Password.Length==0)throw new InvalidOperationException("Enter your email and password.");
            var data = await Post(url, new { action = ((Button)sender).Tag, email, password = Password.Password });
            var account = new Account(url, email, data.GetProperty("token").GetString()!, data.GetProperty("uid").GetInt32());
            var next = Open(account);
            if (Include.IsChecked == true)
            {
                // Import with original IDs so an interrupted transfer can be retried.
                db.Transfer(next);
            }
            File.WriteAllBytes(FileAt("session.tmp"), ProtectedData.Protect(JsonSerializer.SerializeToUtf8Bytes(account), null, DataProtectionScope.CurrentUser));
            File.Move(FileAt("session.tmp"), FileAt("session"), true);
            db.Dispose(); db = next; user = account; ProfileView(); Today(this,new RoutedEventArgs()); ShowPage("Dashboard");
        }
        catch (HttpRequestException) {Error.Text="Cannot reach the server. Check the address in Settings and make sure the server is running.";}
        catch (Exception x) { Error.Text = x.Message; }
        finally { Password.Clear(); Panel.IsEnabled = true; }
    }
    async void SignOut(object s, RoutedEventArgs e)
    {
        var old = user!; File.Delete(FileAt("session")); user = null; db.Dispose(); db = Open(null); ProfileView(); ShowPage("Profile");
        try { await Post(old.url, new { action = "logout", old.token }); } catch { if(user==null)AccountMessage.Text = "Disconnected locally. Server session could not be revoked."; }
    }
    async Task Sync(Account account, Store store)
    {
        syncing = true; status = "Syncing";
        try
        {
            while (user == account && db == store && !exit)
            {
                var rows = store.Batch(); if (rows.Count == 0) { status = "Up to date"; break; }
                var response = await Post(account.url, new { action = "sync", account.token, rows, today = Day(DateTime.Today) });
                if (exit || db != store) return;
                if (!response.GetProperty("ok").GetBoolean()) throw new Exception();
                store.Ack(rows);
            }
        }
        catch (InvalidOperationException e) { if (db == store) status = e.Message; }
        catch { if (db == store) status = "Offline or sync failed · retrying"; }
        finally { syncing = false; retry = db == store ? DateTime.UtcNow.AddSeconds(30) : DateTime.MinValue; }
    }
}
