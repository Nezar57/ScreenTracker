using System;
using System.IO;
using System.Threading.Tasks;
using System.Windows;
using System.Windows.Controls;
using System.Linq;
class Test
{
 [STAThread] static void Main(string[] args){
 var app=new Application();
 var folder=Directory.CreateTempSubdirectory().FullName;
 var w=new Dashboard(folder,args[0]){ShowInTaskbar=false,ShowActivated=false,Opacity=0};
 T Find<T>(string key)=>(T)w.FindName(key);
 void Click(Button b)=>b.RaiseEvent(new RoutedEventArgs(Button.ClickEvent));
 void Nav(string page)=>Click(Find<StackPanel>("Navigation").Children.Cast<Button>().Single(b=>(string)b.Tag==page));
 void Check(string page){
 w.UpdateLayout();
 if(Find<TextBlock>("TitleText").Text!=page)throw new Exception(page+" missing: "+Find<TextBlock>("Error").Text);
 Console.WriteLine("PASS "+page);
 }
 async Task Submit(){
 Find<TextBox>("Email").Text=Path.GetFileName(folder)+"@example.org";
 Find<PasswordBox>("Password").Password="temporary-12345";
 Click(Find<Button>("Submit"));
 for(int i=0;i<100&&!Find<Grid>("Panel").IsEnabled;i++)await Task.Delay(100);
 }
 w.ContentRendered+=async (_,_)=>{
 try{
 Check("Dashboard");
 Click(Find<Button>("ThemeButton"));
 if(!File.Exists(Path.Combine(folder,"dark")))throw new Exception("Theme failed");
 var range=Find<Button>("Span");
 for(int mode=0;mode<2;mode++){
     await Task.Delay(350);Click(range);await Task.Delay(100);
     var menu=Find<Border>("RangeMenu");
     bool valid=menu.IsVisible && menu.ActualWidth>=150 && menu.Background.ToString()==w.Resources["MenuFill"].ToString();
     Click((Button)Find<StackPanel>("Periods").Children[mode]);
     Console.WriteLine($"menu {valid} {menu.ActualWidth} {menu.Background} {w.Resources["MenuFill"]}");
     if(!valid)throw new Exception("Menu verification failed");
     Click(Find<Button>("ThemeButton"));
 }
 Console.WriteLine("PASS themed popup");
 var overview=Find<StackPanel>("Overview");
 var scroll=Find<ScrollViewer>("Scroll");
 foreach(int period in new[]{1,2,0}){
     Click(range);Click((Button)Find<StackPanel>("Periods").Children[period]);w.UpdateLayout();
     if(range.ActualWidth<140 || scroll.ActualWidth-overview.TranslatePoint(new Point(overview.ActualWidth,0),scroll).X<24)
         throw new Exception("Range width or right margin failed");
 }
 Console.WriteLine("PASS time range and scrollbar clearance");
 Click(range);Click((Button)Find<StackPanel>("Periods").Children[3]);
 Find<DatePicker>("FromDate").SelectedDate=new DateTime(2024,2,28);
 Find<DatePicker>("ToDate").SelectedDate=new DateTime(2024,3,1);
 Click(Find<Button>("ApplyDatesButton"));
 if(Find<TextBlock>("RangeText").Text!="Custom"||!Find<TextBlock>("DateLabel").Text.Contains("2024"))throw new Exception("Custom range failed");
 Click(Find<Button>("TodayButton"));
 if(Find<TextBlock>("RangeText").Text!="Day")throw new Exception("Today reset failed");
 Console.WriteLine("PASS custom dates and Today");
 var iconMethod=typeof(Dashboard).Assembly.GetType("AppIcons").GetMethod("View");
 foreach(var key in new[]{"File Explorer","ChatGPT","msedge"}){
     var img=(Image)iconMethod.Invoke(null,new object[]{key});
     for(int i=0;i<80&&img.Source==null&&img.Visibility!=Visibility.Collapsed;i++)await Task.Delay(100);
     Console.WriteLine(key+" icon: "+img.Source?.Width);
     if(key=="File Explorer"&&img.Source==null)throw new Exception("Missing shell icon");
 }
 var initial=Find<TextBlock>("Total").Text;
 Nav("Break reminders"); Check("Break reminders");
 for(int i=0;i<150&&Find<TextBlock>("CatalogStatus").Text.StartsWith("Finding");i++)await Task.Delay(100);
 Click(Find<Button>("Picker"));await Task.Delay(100);
 var list=Find<ListBox>("TargetApp");
 Console.WriteLine("Picker count "+list.Items.Count);
 if(list.Items.Count<5)throw new Exception("Installed apps missing");
 Find<TextBox>("SearchApp").Text="File Explorer";
 if(list.Items.Count==0)throw new Exception("Search failed");
 list.UpdateLayout();
 var item=(ListBoxItem)list.ItemContainerGenerator.ContainerFromIndex(0);
 var option=(Border)item.Template.FindName("Option",item);
 option.RaiseEvent(new System.Windows.Input.MouseButtonEventArgs(System.Windows.Input.Mouse.PrimaryDevice,Environment.TickCount,System.Windows.Input.MouseButton.Left){RoutedEvent=UIElement.MouseLeftButtonUpEvent});
 if(Find<TextBlock>("SelectedName").Text!="File Explorer")throw new Exception("Selection failed");
 Find<TextBox>("Minutes").Text="15";
 Click(Find<Button>("SaveReminder"));
 Nav("Dashboard");Nav("Break reminders");
 var rows=Find<StackPanel>("LimitRows");
 var row=(DockPanel)rows.Children[0];
 Click(row.Children.OfType<Button>().Single(b=>b.Content.ToString()=="Edit"));
 if(Find<TextBox>("Minutes").Text!="15")throw new Exception("Saved limit missing");
 Find<TextBox>("Minutes").Text="25";
 Click(Find<Button>("SaveReminder"));
 Click(Find<Button>("EditDefault"));
 if(Find<TextBox>("Minutes").Text!="00")throw new Exception("Default changed");
 Find<TextBox>("Hours").Text="1";
 Click(Find<Button>("SaveReminder"));
 Nav("Dashboard");Nav("Break reminders");
 if(Find<TextBlock>("DefaultDuration").Text!="1 h")throw new Exception("Default reminder failed");
 row=(DockPanel)rows.Children[0];
 Click(row.Children.OfType<Button>().Single(b=>b.Content.ToString()=="Edit"));
 if(Find<TextBox>("Minutes").Text!="25")throw new Exception("Edit failed");
 Click(row.Children.OfType<Button>().Single(b=>b.Content.ToString()=="Delete"));
 Nav("Dashboard");Nav("Break reminders");
 if(rows.Children[0] is DockPanel)throw new Exception("Delete failed");
 Console.WriteLine("PASS saved limit list, editing, default and deletion");
 Nav("Settings");Check("Settings");
 if(w.FindName("Url")!=null||w.FindName("Endpoint")!=null||w.FindName("ServerInfo")!=null)throw new Exception("Server controls still visible");
 Nav("About");Check("About");await Task.Delay(2300);
 Nav("Dashboard");if(Find<TextBlock>("Total").Text==initial)throw new Exception("Tracking stopped");
 if(Find<Grid>("Breakdown").Children.Count==0 || Find<Grid>("Breakdown").Children.Count!=Find<WrapPanel>("Legend").Children.Count)throw new Exception("Breakdown failed");
 Click(Find<Button>("ThemeButton"));
 Console.WriteLine("PASS theme toggle and app legend");
 Click(Find<Button>("AccountButton"));Check("Sign in");
 Click(Find<Button>("Alternative"));Check("Create account");
 await Submit();Check("Dashboard");
 Nav("Profile");Check("Profile");
 foreach(var control in new[]{"Status","SyncInfo"})
   if(Find<TextBlock>(control).Text.Contains("pending",StringComparison.OrdinalIgnoreCase))throw new Exception("Pending count displayed");
 if(!Find<Button>("Logout").IsVisible)throw new Exception("Missing sign out");
 Click(Find<Button>("Logout"));Nav("Dashboard");
 Click(Find<Button>("AccountButton"));await Submit();Check("Dashboard");
 if(!File.Exists(Path.Combine(folder,"session")))throw new Exception("Session missing");
 Console.WriteLine("PASS account round trip and background recording");
 }catch(Exception e){Console.Error.WriteLine(e);Environment.ExitCode=1;}
 Find<System.Windows.Controls.Primitives.Popup>("Choices").IsOpen=false;
 app.Shutdown();
 };
 app.Run(w);
 }
}
