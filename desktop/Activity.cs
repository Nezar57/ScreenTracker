using System;
using System.Diagnostics;
using System.Linq;
using System.Runtime.InteropServices;
using System.Text;
using Microsoft.Data.Sqlite;
using System.Collections.Generic;

record Row(string rid, string device, string day, string app, int seconds);

sealed class Store : IDisposable
{
    readonly SqliteConnection db;
    readonly string device;
    public Store(string path)
    {
        db = new SqliteConnection(new SqliteConnectionStringBuilder { DataSource = path }.ToString()); db.Open();
        Run("PRAGMA journal_mode=WAL; CREATE TABLE IF NOT EXISTS usage(rid TEXT PRIMARY KEY,day TEXT,app TEXT,seconds INTEGER,state INTEGER); CREATE INDEX IF NOT EXISTS pending ON usage(state); CREATE INDEX IF NOT EXISTS dates ON usage(day); CREATE TABLE IF NOT EXISTS machine(id TEXT PRIMARY KEY);");
        Run("CREATE TABLE IF NOT EXISTS stages(app TEXT PRIMARY KEY COLLATE NOCASE,day TEXT,stamp TEXT)");
        Run("CREATE TABLE IF NOT EXISTS links(name TEXT PRIMARY KEY COLLATE NOCASE,app TEXT NOT NULL)");
        Run("CREATE TABLE IF NOT EXISTS limits(app TEXT PRIMARY KEY COLLATE NOCASE, minutes INTEGER NOT NULL); CREATE TABLE IF NOT EXISTS reminded(app TEXT PRIMARY KEY COLLATE NOCASE,day TEXT NOT NULL);");
        using(var q=Cmd("SELECT app,minutes FROM limits"))
        using(var r=q.ExecuteReader())while(r.Read())limits[r.GetString(0)]=r.GetInt32(1);
        Run("INSERT INTO machine SELECT $a WHERE NOT EXISTS(SELECT 1 FROM machine)", Guid.NewGuid().ToString("N"));
        device = (string)Cmd("SELECT id FROM machine").ExecuteScalar()!;
    }
    SqliteCommand Cmd(string sql, params object[] args)
    {
        var q = db.CreateCommand(); q.Transaction = transaction; q.CommandText = sql;
        for (int i = 0; i < args.Length; i++) q.Parameters.AddWithValue("$" + (char)('a' + i), args[i]); return q;
    }
    void Run(string sql, params object[] args) { using var q = Cmd(sql, args); q.ExecuteNonQuery(); }
    // Only open (state 0) rows may grow. Freeze a batch before crossing the network.
    SqliteTransaction? transaction;
    readonly Dictionary<string,string> open = new();
    // One ordinary row counts elapsed time. ":" cannot occur in a Windows filename.
    // Additional simultaneous apps carry this prefix only in storage and transport.
    public void Sample(IEnumerable<string> names, string day, int seconds)
    {
        var unique = new SortedSet<string>(names, StringComparer.OrdinalIgnoreCase);
        if (unique.Count == 0) return;
        using var tx = db.BeginTransaction();
        transaction = tx;
        try {
        foreach (var name in unique)
            Record(name == unique.Min ? name : ":" + name, day, seconds);
        tx.Commit();
        if(currentDay==day)foreach(var name in unique)today[name]=today.GetValueOrDefault(name)+seconds;
        } finally { transaction = null; }
    }
    public void Record(string app, string day, int seconds)
    {
        using var q = Cmd("UPDATE usage SET seconds=seconds+$a WHERE rid=$b AND day=$c AND app=$d AND state=0 AND seconds+$a<=60", seconds, open.GetValueOrDefault(app, ""), day, app);
        if (q.ExecuteNonQuery() == 0)
        {
            open[app] = Guid.NewGuid().ToString("N"); Run("INSERT INTO usage VALUES($a,$b,$c,$d,0)", open[app], day, app, seconds);
        }
    }
    public List<Row> Batch()
    {
        Run("UPDATE usage SET state=1 WHERE state=0");
        using var q = Cmd("SELECT rid,day,app,seconds FROM usage WHERE state=1 ORDER BY rowid LIMIT 250");
        using var r = q.ExecuteReader(); var rows = new List<Row>();
        while (r.Read()) rows.Add(new(r.GetString(0), device, r.GetString(1), r.GetString(2), r.GetInt32(3))); return rows;
    }
    public void Ack(List<Row> rows)
    {
        using var tx = db.BeginTransaction();
        foreach (var row in rows) { using var q = Cmd("UPDATE usage SET state=2 WHERE rid=$a", row.rid); q.Transaction = tx; q.ExecuteNonQuery(); }
        tx.Commit();
    }
    public long Pending() { using var q = Cmd("SELECT COUNT(*) FROM usage WHERE state<2"); return (long)q.ExecuteScalar()!; }
    public int Elapsed(string start,string end)
    {
        using var q=Cmd("SELECT coalesce(sum(seconds),0) FROM usage WHERE day BETWEEN $a AND $b AND app NOT LIKE ':%'",start,end);
        return Convert.ToInt32(q.ExecuteScalar());
    }
    public Dictionary<string, int> Stats(string start, string end)
    {
        using var q = Cmd("SELECT ltrim(app,':'),sum(seconds) FROM usage WHERE day BETWEEN $a AND $b GROUP BY 1 ORDER BY 2 DESC", start, end);
        using var r = q.ExecuteReader(); var result = new Dictionary<string, int>(); while (r.Read()) result.Add(r.GetString(0), r.GetInt32(1)); return result;
    }
    // Empty key is the profile default. Zero disables notifications.
    readonly Dictionary<string,int> limits = new(StringComparer.OrdinalIgnoreCase);
    readonly Dictionary<string,string> notified = new(StringComparer.OrdinalIgnoreCase);
    Dictionary<string,int> today = new(StringComparer.OrdinalIgnoreCase);
    string? currentDay;
    public int Limit(string app)=>limits.GetValueOrDefault(app,limits.GetValueOrDefault("",120));
    public IEnumerable<KeyValuePair<string,int>> Overrides => limits.Where(pair=>pair.Key.Length>0);
    public bool Customized(string app)=>limits.ContainsKey(app);
    public void SetLimit(string app,int? minutes)
    {
        if(minutes is <0 or >1440)throw new ArgumentOutOfRangeException(nameof(minutes));
        checkedApps.Clear();
        if(minutes==null){
            Run("DELETE FROM limits WHERE app=$a",app);
            limits.Remove(app);
        }else{
            Run("INSERT OR REPLACE INTO limits VALUES($a,$b)",app,minutes.Value);
            limits[app]=minutes.Value;
        }
    }

    readonly HashSet<string> checkedApps=new(StringComparer.OrdinalIgnoreCase);
    public void ResolveRule(string name,Process process)
    {
        if(limits.ContainsKey(name)||!limits.Keys.Any(k=>k.StartsWith("@"))||!checkedApps.Add(name))return;
        try{
            var info=process.MainModule?.FileVersionInfo;
            var labels=new[]{name,info?.ProductName,info?.FileDescription}.Where(v=>!string.IsNullOrWhiteSpace(v))
                .Select(v=>Normalize(v!)).ToHashSet();
            var key=limits.Keys.FirstOrDefault(k=>k.StartsWith("@")&&labels.Contains(Normalize(k[1..])));
            if(key==null)return;
            Link(key[1..],name);SetLimit(name,limits[key]);SetLimit(key,null);
        }catch(Exception){checkedApps.Remove(name);}
    }
    static string Normalize(string value)=>new string(value.Where(char.IsLetterOrDigit).Select(char.ToLowerInvariant).ToArray());
    public void Link(string name,string key)=>Run("INSERT OR REPLACE INTO links VALUES($a,$b)",name,key);
    public Dictionary<string,string> Links(){
        using var q=Cmd("SELECT name,app FROM links");
        using var r=q.ExecuteReader();var result=new Dictionary<string,string>(StringComparer.OrdinalIgnoreCase);
        while(r.Read())result[r.GetString(0)]=r.GetString(1);
        return result;
    }
    public List<string> KnownApps(){
        using var q=Cmd("SELECT DISTINCT ltrim(app,':') FROM usage UNION SELECT app FROM limits WHERE app<>''");
        using var r=q.ExecuteReader();var result=new List<string>();
        while(r.Read())result.Add(r.GetString(0));
        return result;
    }
    public int Stage(string app){
        var limit=Limit(app)*60;
        int difference=today.GetValueOrDefault(app)-limit;
        if(limit==0)return -2;
        if(difference>=0)return difference/900;
        return limit>600&&difference>=-600 ? -1 : -2;
    }
    public List<string> Due(IEnumerable<string> apps,string day){
        if(currentDay!=day){
            today.Clear();notified.Clear();
            foreach(var pair in Stats(day,day))today[pair.Key]=today.GetValueOrDefault(pair.Key)+pair.Value;
            using var q=Cmd("SELECT app,stamp FROM stages WHERE day=$a",day);
            using var r=q.ExecuteReader();while(r.Read())notified[r.GetString(0)]=r.GetString(1);
            currentDay=day;
        }
        var due=new List<string>();
        foreach(var app in apps){
            var minutes=Limit(app);
            int stage=Stage(app);
            if(stage < -1)continue;
            string stamp=$"{Customized(app)}:{minutes}:{stage}";
            if(notified.GetValueOrDefault(app)==stamp)continue;
            Run("INSERT OR REPLACE INTO stages VALUES($a,$b,$c)",app,day,stamp);
            notified[app]=stamp;due.Add(app);
        }
        return due;
    }
    public void Transfer(Store destination)
    {
        Run("ATTACH DATABASE $a AS target", destination.db.DataSource);
        try
        {
            using var tx = db.BeginTransaction();
            using var q = Cmd("INSERT OR IGNORE INTO target.usage SELECT * FROM main.usage; DELETE FROM main.usage;");
            q.Transaction = tx; q.ExecuteNonQuery(); tx.Commit();
        }
        finally { Run("DETACH DATABASE target"); }
    }
    public void Dispose() => db.Dispose();
}

static class OpenWindows
{
    delegate bool Visitor(IntPtr window, IntPtr context);
    [DllImport("user32.dll")] static extern bool EnumWindows(Visitor visit, IntPtr context);
    [DllImport("user32.dll")] static extern bool IsIconic(IntPtr h);
    [DllImport("user32.dll")] static extern bool IsWindowVisible(IntPtr h);
    [DllImport("user32.dll")] static extern IntPtr GetWindow(IntPtr h, uint command);
    [DllImport("user32.dll",EntryPoint="GetWindowLongW")] static extern int Style(IntPtr h,int index);
    [DllImport("user32.dll",CharSet=CharSet.Unicode)] static extern int GetClassName(IntPtr h,StringBuilder b,int n);
    [DllImport("user32.dll")] static extern uint GetWindowThreadProcessId(IntPtr h,out uint pid);
    [DllImport("dwmapi.dll")] static extern int DwmGetWindowAttribute(IntPtr h,int attr,out int value,int size);
    public static string? AppName(string name,string windowClass)
    {
        return name.ToLowerInvariant() switch
        {
            "explorer" => windowClass is "CabinetWClass" or "ExploreWClass" ? "File Explorer" : null,
            "screentracker" or "applicationframehost" or "lockapp" or "logonui" or "searchhost" or "startmenuexperiencehost"
                or "shellexperiencehost" or "screenclippinghost" or "idle" or "textinputhost"
                or "sihost" or "widgets" or "widgetservice" or "dwm" or "runtimebroker" => null,
            _ => name
        };
    }
    public static HashSet<string> Current(Action<string,Process>? observe=null)
    {
        var names=new HashSet<string>(StringComparer.OrdinalIgnoreCase);
        var seen=new HashSet<uint>();
        EnumWindows((h,_)=>{
            if(!IsWindowVisible(h)||IsIconic(h))return true;
            int ex=Style(h,-20);
            if((ex & 0x40000)==0 && ((ex & 0x08000080)!=0 || GetWindow(h,4)!=IntPtr.Zero))return true;
            // App-cloaked helpers are hidden. Shell-cloaked windows on other desktops still count.
            if(DwmGetWindowAttribute(h,14,out int cloak,4)==0 && (cloak & 1)!=0)return true;
            var c=new StringBuilder(256); GetClassName(h,c,256);
            if(c.ToString() is "Progman" or "WorkerW" or "Shell_TrayWnd" or "Shell_SecondaryTrayWnd" or "#32768" or "MultitaskingViewFrame" or "Windows.UI.Core.CoreWindow")return true;
            GetWindowThreadProcessId(h,out uint id);
            if(seen.Contains(id))return true;
            try{
                using var process=Process.GetProcessById((int)id);
                var name=AppName(process.ProcessName,c.ToString());
                if(string.IsNullOrEmpty(name))return true;
                seen.Add(id);
                if(names.Add(name.Length>127?name[..127]:name)) observe?.Invoke(name,process);
            }catch(Exception){ /* A window may close during enumeration. */ }
            return true;
        },IntPtr.Zero);
        return names;
    }
}
