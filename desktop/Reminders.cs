using System;
using System.Collections.Generic;
using System.Windows.Input;
using System.Threading.Tasks;
using System.Linq;
using System.Windows;
using System.Windows.Controls;
using Forms=System.Windows.Forms;

public partial class Dashboard
{
    static string LimitText(int minutes) => minutes==0 ? "Off" :
        minutes<60 ? $"{minutes} min" : minutes%60==0 ? $"{minutes/60} h" : $"{minutes/60} h {minutes%60} min";

    List<AppOption> options=new();
    AppOption selected=new("Default for all apps","");
    string Target=>selected.Key!.StartsWith("@")?db.Links().GetValueOrDefault(selected.Name,selected.Key!):selected.Key!;
    int generation;
    async void LoadReminders()
    {
        int request=++generation;
        selected=new("Default for all apps","");
        RefreshLimit();
        CatalogStatus.Text="Finding installed apps…";
        var known=db.KnownApps().Where(n=>!n.StartsWith("@")&&OpenWindows.AppName(n,"")!=null)
            .Select(n=>new AppOption(Label(n),n)).ToList();
        options=known.Prepend(selected).ToList();
        try{
            var installed=await Task.Run(AppCatalog.Read);
            if(request!=generation||ReminderPage.Visibility!=Visibility.Visible)return;
            var links=db.Links();
            installed=installed.Where(a=>a.Key==null||OpenWindows.AppName(a.Key,"")!=null)
                .Where(a=>!a.Name.Equals("ScreenTracker",StringComparison.OrdinalIgnoreCase))
                .Select(a=>links.TryGetValue(a.Name,out var exe)?new AppOption(a.Name,exe):a).ToList();
            var keys=installed.Where(a=>a.Key!=null).Select(a=>a.Key).ToHashSet(StringComparer.OrdinalIgnoreCase);
            options=installed.Concat(known.Where(a=>!keys.Contains(a.Key)))
                .OrderBy(a=>a.Name,StringComparer.CurrentCultureIgnoreCase)
                .Prepend(new AppOption("Default for all apps","")).ToList();
            CatalogStatus.Text=$"{options.Count-1} apps available";
            if(Choices.IsOpen)FilterApps();
        }catch(Exception){if(request==generation)CatalogStatus.Text="Showing recorded apps.";}
    }
    void OpenPicker(object sender,RoutedEventArgs e){
        SearchApp.Clear();FilterApps();Choices.IsOpen=true;
    }
    void FocusSearch(object? sender,EventArgs e)=>SearchApp.Focus();
    void FilterApps(object sender,TextChangedEventArgs e)=>FilterApps();
    void FilterApps(){
        var text=SearchApp.Text.Trim();
        var matches=options.Where(a=>a.Name.Contains(text,StringComparison.OrdinalIgnoreCase)||
            a.Detail.Contains(text,StringComparison.OrdinalIgnoreCase)).ToList();
        TargetApp.ItemsSource=matches;
        TargetApp.SelectedIndex=matches.Count==0?-1:0;
        if(matches.Count>0)TargetApp.ScrollIntoView(matches[0]);
        Matches.Text=matches.Count==0?"No matching apps.":"Search by app or executable name";
    }
    void SearchKey(object sender,KeyEventArgs e){
        if(e.Key==Key.Escape)Choices.IsOpen=false;
        else if(e.Key==Key.Enter&&TargetApp.SelectedItem is AppOption a)Choose(a);
        else if(e.Key==Key.Down&&sender==SearchApp)TargetApp.Focus();
        else return;
        e.Handled=true;
    }
    void PickApp(object sender,MouseButtonEventArgs e){
        if(((FrameworkElement)sender).DataContext is AppOption a)Choose(a);
    }
    void Choose(AppOption a){
        Choices.IsOpen=false;
        selected=a.Key==null?new AppOption(a.Name,"@"+a.Name):a;
        RefreshLimit();
    }
    void RefreshLimit()
    {
        SelectedName.Text=selected.Name;
        var key=Target;
        var limit=db.Limit(key);
        var display=limit==0?120:limit;
        EnabledReminder.IsChecked=limit>0;
        Hours.Text=(display/60).ToString();
        Minutes.Text=(display%60).ToString("00");
        ResetReminder.Visibility=key!="" && db.Customized(key)?Visibility.Visible:Visibility.Collapsed;
        RuleInfo.Text=key=="" ? $"Current default · {LimitText(limit)}. Choose an app above to set its own reminder." :
            selected.Detail+" · "+(db.Customized(key)?"Custom reminder":"Using default")+" · "+LimitText(limit);
        ReminderResult.Text="";
    }
    void SaveLimit(object sender,RoutedEventArgs e)
    {
        int value=0;
        if(EnabledReminder.IsChecked==true){
            if(!int.TryParse(Hours.Text,out int h)||!int.TryParse(Minutes.Text,out int m)||
                h<0||h>24||m<0||m>59||h*60+m is <1 or >1440){
                ReminderResult.Text="Enter a time from 1 minute to 24 hours. Minutes must be 0–59.";
                return;
            }
            value=h*60+m;
        }
        UpdateLimit(value);
    }
    void ResetLimit(object sender,RoutedEventArgs e)=>UpdateLimit(null);
    void UpdateLimit(int? value)
    {
        try{
            db.SetLimit(Target,value);
            RefreshLimit();
            ReminderResult.Text="Saved for this profile on this PC.";
        }catch(Microsoft.Data.Sqlite.SqliteException){ReminderResult.Text="Could not save. Check local storage.";}
    }
    void Dismiss(object sender,RoutedEventArgs e)=>Alert.Visibility=Visibility.Collapsed;
    void CheckReminders(System.Collections.Generic.IEnumerable<string> names,string day)
    {
        var due=db.Due(names,day);
        if(due.Count==0)return;
        var parts=new List<string>();
        bool reached=false, early=false, repeat=false;
        foreach(var app in due){
            int stage=db.Stage(app);
            var name=Label(app);var limit=LimitText(db.Limit(app));
            if(stage==-1){early=true; parts.Add($"{name} · 10 minutes until your {limit} reminder.");}
            else if(stage>0){repeat=true;parts.Add($"{name} · {stage*15} minutes past your {limit} limit. Time for a break.");}
            else if(db.Customized(app)){reached=true;parts.Add($"You've reached your {limit} daily limit for {name}.");}
            else parts.Add($"You've used {name} for {limit} today. Maybe you should take a break now.");
        }
        var message=string.Join(" ",parts);
        AlertText.Text=message;
        Alert.Visibility=Visibility.Visible;
        var title=reached?"Daily app limit reached":repeat?"Break reminder":early?"10 minutes left":"Time for a break";
        tray.ShowBalloonTip(10000,title,message.Length>240?message[..237]+"…":message,Forms.ToolTipIcon.Info);
    }
}
