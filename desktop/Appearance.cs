using System;
using System.IO;
using System.Linq;
using System.Collections.Generic;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Media;
using System.Windows.Interop;
using System.Runtime.InteropServices;

public partial class Dashboard
{
    bool dark;
    [DllImport("dwmapi.dll")]
    static extern int DwmSetWindowAttribute(IntPtr window, int attribute, ref int value, int size);

    protected override void OnSourceInitialized(EventArgs e)
    {
        base.OnSourceInitialized(e);
        var source = (HwndSource)PresentationSource.FromVisual(this);
        source.AddHook(TitleBarMessage);
        ApplyTitleBar();
    }

    IntPtr TitleBarMessage(IntPtr hwnd, int message, IntPtr wParam, IntPtr lParam, ref bool handled)
    {
        // Reapply after Windows has processed activation or a system theme change.
        if (message is 0x0086 or 0x031A or 0x001A)
            Dispatcher.InvokeAsync(ApplyTitleBar);
        return IntPtr.Zero;
    }

    void ApplyTitleBar()
    {
        var hwnd = new WindowInteropHelper(this).Handle;
        if (hwnd == IntPtr.Zero || !OperatingSystem.IsWindowsVersionAtLeast(10,0,17763)) return;
        void Set(int attribute, int value) => DwmSetWindowAttribute(hwnd,attribute,ref value,sizeof(int));
        int ColorRef(string key)
        {
            if (SystemParameters.HighContrast) return -1;
            var c = ((SolidColorBrush)Resources[key]).Color;
            return c.R | (c.G << 8) | (c.B << 16);
        }
        Set(OperatingSystem.IsWindowsVersionAtLeast(10,0,18985) ? 20 : 19,
            dark && !SystemParameters.HighContrast ? 1 : 0);
        if (OperatingSystem.IsWindowsVersionAtLeast(10,0,22000))
        {
            Set(35, ColorRef("CanvasColor"));
            Set(36, ColorRef("Ink"));
        }
    }
    static Brush Paint(string hex)
    {
        var brush = (SolidColorBrush)new BrushConverter().ConvertFromString(hex)!;
        brush.Freeze();
        return brush;
    }
    void SwitchTheme(object sender, RoutedEventArgs e)
    {
        if (dark) File.Delete(FileAt("dark"));
        else File.WriteAllText(FileAt("dark"),"1");
        ApplyTheme(!dark);
    }
    void ApplyTheme(bool night)
    {
        dark = night;
#pragma warning disable WPF0001
        ThemeMode = night ? System.Windows.ThemeMode.Dark : System.Windows.ThemeMode.Light;
#pragma warning restore WPF0001
        ThemeButton.Content = night ? "☀  Light mode" : "☾  Dark mode";
        Resources["MenuFill"]=Paint(night?"#18312F":"#EFFAF5");
        Resources["MenuHover"]=Paint(night?"#34665D":"#C0EAD9");
        Resources["CanvasColor"]=Paint(night?"#101A1C":"#F2F6F5");
        Resources["SurfaceColor"]=Paint(night?"#1A292C":"#FFFFFF");
        Resources["Ink"]=Paint(night?"#EBF6F3":"#183D36");
        Resources["Muted"]=Paint(night?"#ADC4C1":"#506A64");
        Resources["Track"]=Paint(night?"#324548":"#E4EFEB");
        Resources["Accent"]=Paint(night?"#93E5CD":"#145447");
        Resources["Tint"]=Paint(night?"#244A43":"#DDF1E9");
        Resources["Warning"]=Paint(night?"#FFADA4":"#AC382A");
        ApplyTitleBar();
    }
    static string Label(string app) => app.ToLowerInvariant() switch
    {
        "msedge"=>"Microsoft Edge", "chatgpt"=>"ChatGPT", "chrome"=>"Google Chrome",
        "firefox"=>"Firefox", "code"=>"Visual Studio Code", "screentracker"=>"ScreenTracker",
        _=>app
    };
    readonly Dictionary<string, Brush> colors = new(StringComparer.OrdinalIgnoreCase)
    {
        ["msedge"]=Paint("#EFBA30"), ["ChatGPT"]=Paint("#EA5866"),
        ["File Explorer"]=Paint("#4A96F3"), ["ScreenTracker"]=Paint("#17AA8E")
    };
    Brush AppColor(string key)
    {
        if(colors.TryGetValue(key,out var brush))return brush;
        string[] palette={"#9265EB","#EF853D","#31BACD","#E56AB2","#82B747","#697CEA","#AC7860","#D29FE4"};
        int i=colors.Count-4;
        if(i<palette.Length) brush=Paint(palette[i]);
        else {
            double hue=i*2.399963;
            byte Channel(double phase)=>(byte)(143+92*Math.Cos(hue+phase));
            brush=new SolidColorBrush(Color.FromRgb(Channel(0),Channel(2.094),Channel(4.189)));
        }
        return colors[key]=brush;
    }
    void RoundBar(object sender,SizeChangedEventArgs e)
    {
        var radius=e.NewSize.Height/2;
        Breakdown.Clip=new RectangleGeometry(new Rect(e.NewSize),radius,radius);
    }
    void RenderUsage(Dictionary<string,int> apps,int elapsed)
    {
        Apps.Children.Clear(); Legend.Children.Clear();
        Breakdown.Children.Clear(); Breakdown.ColumnDefinitions.Clear();
        if(apps.Count==0){
            Apps.Children.Add(new TextBlock{Text="No application activity for this period."});
            return;
        }
        double combined=apps.Values.Sum();
        foreach(var pair in apps){
            var color=AppColor(pair.Key);
            var name=Label(pair.Key);
            var duration=Duration(pair.Value);
            var share=pair.Value/combined;
            var tooltip=$"{name}   ·   {duration}   ·   {share:P1}";
            var segment=new Border{Background=color,ToolTip=tooltip};
            Grid.SetColumn(segment,Breakdown.ColumnDefinitions.Count);
            Breakdown.ColumnDefinitions.Add(new ColumnDefinition{Width=new GridLength(pair.Value,GridUnitType.Star)});
            Breakdown.Children.Add(segment);
            var entry=new StackPanel{Orientation=Orientation.Horizontal,Margin=new Thickness(0,12,22,0),ToolTip=tooltip};
            entry.Children.Add(new Border{Width=13,Height=13,CornerRadius=new CornerRadius(7),Background=color,Margin=new Thickness(0,0,7,0)});
            entry.Children.Add(new TextBlock{Text=name,MaxWidth=220,TextTrimming=TextTrimming.CharacterEllipsis,FontWeight=FontWeights.SemiBold});
            var pct=new TextBlock{Text=share<0.005?"<1%":share.ToString("P0"),Margin=new Thickness(7,0,0,0)};
            pct.SetResourceReference(ForegroundProperty,"Muted");
            entry.Children.Add(pct);Legend.Children.Add(entry);
            var row=new DockPanel{Margin=new Thickness(0,17,0,8)};
            var time=new TextBlock{VerticalAlignment=VerticalAlignment.Center,ToolTip="Daily reminder · "+LimitText(db.Limit(pair.Key)),Text=duration,FontWeight=FontWeights.SemiBold};
            DockPanel.SetDock(time,Dock.Right);row.Children.Add(time);
            row.Children.Add(AppIcons.View(pair.Key));
            row.Children.Add(new TextBlock{FontSize=22,FontWeight=FontWeights.SemiBold,VerticalAlignment=VerticalAlignment.Center,Text=name,TextTrimming=TextTrimming.CharacterEllipsis});
            Apps.Children.Add(row);
            var track=new Grid{Height=15};
            double fraction=Math.Min(1,pair.Value/(double)Math.Max(1,elapsed));
            track.ColumnDefinitions.Add(new ColumnDefinition{Width=new GridLength(fraction,GridUnitType.Star)});
            track.ColumnDefinitions.Add(new ColumnDefinition{Width=new GridLength(1-fraction,GridUnitType.Star)});
            var rail=new Border{CornerRadius=new CornerRadius(8)};
            rail.SetResourceReference(Border.BackgroundProperty,"Track");
            Grid.SetColumnSpan(rail,2);track.Children.Add(rail);
            track.Children.Add(new Border{Background=color,CornerRadius=new CornerRadius(8)});
            Apps.Children.Add(track);
        }
    }
}
