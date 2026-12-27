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
        CloseEditor();
        CatalogStatus.Text="Finding installed apps…";
        var known=db.KnownApps().Where(n=>!n.StartsWith("@")&&OpenWindows.AppName(n,"")!=null)
            .Select(n=>new AppOption(Label(n),n)).ToList();
        options=known;
        ShowLimits();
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
                .ToList();
            ShowLimits();
            CatalogStatus.Text=$"{options.Count} apps available";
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
        LimitEditor.Visibility=Visibility.Visible;Enter(LimitEditor);
        LimitEditor.UpdateLayout();LimitEditor.BringIntoView();Hours.Focus();Hours.SelectAll();
    }
    void EditDefaultLimit(object sender,RoutedEventArgs e)=>Choose(new AppOption("Default time limit",""));
    void CloseEditor(){
        LimitEditor.Visibility=Visibility.Collapsed;
        SelectedName.Text="Choose application";
        ReminderResult.Text=LimitError.Text="";
    }
    void CancelLimit(object sender,RoutedEventArgs e)=>CloseEditor();
    void ShowLimits(){
        DefaultDuration.Text=LimitText(db.Limit(""));
        LimitRows.Children.Clear();
        var entries=db.Overrides.Select(pair=>{
            var key=pair.Key;
            var title=key.StartsWith("@")?key[1..]:Label(key);
            if(title==key)title=options.FirstOrDefault(a=>string.Equals(a.Key,key,StringComparison.OrdinalIgnoreCase))?.Name??title;
            return new AppOption(title,key);
        }).OrderBy(a=>a.Name,StringComparer.CurrentCultureIgnoreCase);
        foreach(var app in entries){
            var row=new DockPanel{Margin=new Thickness(0,8,0,8)};
            var delete=new Button{Content="Delete",ToolTip="Restore the default for "+app.Name};
            var edit=new Button{Content="Edit",Margin=new Thickness(4,2,8,2)};
            edit.Click+=(_,_)=>Choose(app);
            delete.Click+=(_,_)=>{CloseEditor();selected=app;UpdateLimit(null);};
            foreach(var button in new[]{delete,edit}){
                DockPanel.SetDock(button,Dock.Right);row.Children.Add(button);
            }
            var info=new StackPanel{VerticalAlignment=VerticalAlignment.Center};
            info.Children.Add(new TextBlock{Text=app.Name,ToolTip=app.Detail,FontWeight=FontWeights.SemiBold,TextTrimming=TextTrimming.CharacterEllipsis});
            var duration=new TextBlock{Text=LimitText(db.Limit(app.Key!)),FontSize=18};
            duration.SetResourceReference(TextBlock.ForegroundProperty,"Muted");
            info.Children.Add(duration);row.Children.Add(info);LimitRows.Children.Add(row);
        }
        if(LimitRows.Children.Count==0)LimitRows.Children.Add(new TextBlock{Text="No custom limits yet."});
    }
    void RefreshLimit()
    {
        SelectedName.Text=Target==""?"Choose application":selected.Name;
        EditTitle.Text=selected.Name;
        var key=Target;
        var limit=db.Limit(key);
        var display=limit==0?120:limit;
        EnabledReminder.IsChecked=limit>0;
        Hours.Text=(display/60).ToString();
        Minutes.Text=(display%60).ToString("00");
        RuleInfo.Text=key=="" ? $"Current default · {LimitText(limit)}." :
            selected.Detail+" · "+(db.Customized(key)?"Custom reminder":"Using default")+" · "+LimitText(limit);
        ReminderResult.Text=LimitError.Text="";
    }
    void SaveLimit(object sender,RoutedEventArgs e)
    {
        int value=0;
        if(EnabledReminder.IsChecked==true){
            if(!int.TryParse(Hours.Text,out int h)||!int.TryParse(Minutes.Text,out int m)||
                h<0||h>24||m<0||m>59||h*60+m is <1 or >1440){
                LimitError.Text="Enter a time from 1 minute to 24 hours. Minutes must be 0–59.";
                return;
            }
            value=h*60+m;
        }
        UpdateLimit(value);
    }
    void UpdateLimit(int? value)
    {
        try{
            db.SetLimit(Target,value);
            CloseEditor();ShowLimits();
            ReminderResult.Text=value==null?$"{selected.Name} now uses the default.":"Saved for this profile on this PC.";
            Scroll.ScrollToTop();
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
