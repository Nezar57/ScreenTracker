using Microsoft.Win32;
using System;
using System.Collections.Generic;
using System.IO;
using System.Linq;
using System.Xml.Linq;

record AppOption(string Name,string? Key)
{
    public string Detail => Key switch { null=>"Automatic", ""=>"Default", string value when value.StartsWith("@")=>"Automatic", "File Explorer"=>"explorer.exe", _=>Key+".exe" };
}

static class AppCatalog
{
    static string? Executable(string? path)
    {
        if(string.IsNullOrWhiteSpace(path))return null;
        path=Environment.ExpandEnvironmentVariables(path.Trim().TrimStart('"'));
        int end=path.LastIndexOf(".exe",StringComparison.OrdinalIgnoreCase);
        if(end<0)return null;
        var key=Path.GetFileNameWithoutExtension(path[..(end+4)]);
        if(key.Length==0||key.StartsWith("unins",StringComparison.OrdinalIgnoreCase)||
           key.ToLowerInvariant() is "msiexec" or "setup" or "update" or "rundll32" or "cmd" or "powershell")return null;
        return OpenWindows.AppName(key,"CabinetWClass");
    }

    static string? Package(dynamic item,string id)
    {
        string? folder=item.ExtendedProperty("System.AppUserModel.PackageInstallPath") as string;
        if(string.IsNullOrEmpty(folder))return null;
        var manifest=XDocument.Load(Path.Combine(folder,"AppxManifest.xml"));
        var app=manifest.Descendants().FirstOrDefault(n=>n.Name.LocalName=="Application" &&
            string.Equals((string?)n.Attribute("Id"),id,StringComparison.OrdinalIgnoreCase));
        return Executable((string?)app?.Attribute("Executable"));
    }

    public static List<AppOption> Read()=>Read(null);
    public static List<AppOption> Read(Action<string,string>? icon)
    {
        var apps=new Dictionary<string,AppOption>(StringComparer.OrdinalIgnoreCase);
        void Add(string name,string? key){
            name=name.Trim();
            if(name.Length==0||name.StartsWith("Uninstall ",StringComparison.OrdinalIgnoreCase))return;
            if(!apps.TryGetValue(name,out var old)||old.Key==null)apps[name]=new(name,key);
        }
        Add("File Explorer","File Explorer");
        icon?.Invoke("File Explorer",Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.Windows),"explorer.exe"));
        try{
            dynamic shell=Activator.CreateInstance(Type.GetTypeFromProgID("Shell.Application")!)!;
            foreach(dynamic item in shell.Namespace("shell:AppsFolder").Items()){
                try{
                    string name=item.Name;
                    string path=item.Path;
                    string? target=item.ExtendedProperty("System.Link.TargetParsingPath") as string;
                    string? key=Executable(target)??Executable(path);
                    if(path.Contains('!')){
                        try{ key=Package(item,path.Split('!').Last())??key; }catch(Exception){ }
                        Add(name,key);
                        if(key!=null)icon?.Invoke(key,@"shell:AppsFolder\"+path);
                    }else if(key!=null){
                        Add(name,key);
                        icon?.Invoke(key,Executable(target)!=null?target!:path);
                    }
                }catch(Exception){ /* Windows may remove a shortcut during enumeration. */ }
            }
        }catch(Exception){ /* Registry entries are still available without Shell. */ }
        foreach(var hive in new[]{RegistryHive.CurrentUser,RegistryHive.LocalMachine})
        foreach(var view in new[]{RegistryView.Registry64,RegistryView.Registry32}){
            using var root=RegistryKey.OpenBaseKey(hive,view);
            using var entries=root.OpenSubKey(@"SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall");
            if(entries==null)continue;
            foreach(var sub in entries.GetSubKeyNames()){
                try{
                    using var entry=entries.OpenSubKey(sub);
                    if(entry?.GetValue("DisplayName") is not string name||entry.GetValue("SystemComponent") is 1 ||
                       entry.GetValue("ParentKeyName")!=null||entry.GetValue("ReleaseType") is "Update" or "Hotfix" or "Security Update")continue;
                    string? key=Executable(entry.GetValue("DisplayIcon") as string);
                    if(key!=null && entry.GetValue("DisplayIcon") is string file)icon?.Invoke(key,file);
                    if(key==null && entry.GetValue("InstallLocation") is string folder && Path.IsPathFullyQualified(folder) && !folder.StartsWith(@"\\") && Directory.Exists(folder)){
                        var candidates=Directory.EnumerateFiles(folder,"*.exe").Select(Executable).Where(k=>k!=null).Take(2).ToArray();
                        if(candidates.Length==1)key=candidates[0];
                    }
                    Add(name,key);
                }catch(Exception){ /* Skip inaccessible entries. */ }
            }
        }
        static string Canonical(string s)=>new string(s.Where(char.IsLetterOrDigit).Select(char.ToLowerInvariant).ToArray());
        var resolved=apps.Values.Where(v=>v.Key!=null).ToList();
        return apps.Values.Select(a=>{
            if(a.Key!=null)return a;
            var normalized=Canonical(a.Name);
            var match=resolved.FirstOrDefault(v=>Canonical(v.Key!)==normalized);
            return match==null?a:new AppOption(a.Name,match.Key);
        }).ToList();
    }
}
