using System.Net.Http.Json;
using System.Text.Json;
if(OpenWindows.AppName("ScreenTracker","WPF")!=null || OpenWindows.AppName("explorer","Progman")!=null || OpenWindows.AppName("Explorer","CabinetWClass")!="File Explorer" ||
   OpenWindows.AppName("ApplicationFrameHost","ApplicationFrameWindow")!=null) throw new Exception("Shell filtering failed");
Console.WriteLine("PASS File Explorer and host filters");
var path=Path.Combine(Path.GetTempPath(),Guid.NewGuid().ToString());
Directory.CreateDirectory(path);
const string day="2026-12-23";
var reminderFile=path+"/reminders";
string[] running={"game","browser","muted","long"};
using(var reminders=new Store(reminderFile)){
 using var program=System.Diagnostics.Process.GetCurrentProcess();
 var automatic="@"+program.ProcessName;
 reminders.SetLimit(automatic,180);
 reminders.ResolveRule(program.ProcessName,program);
 if(reminders.Limit(program.ProcessName)!=180 || reminders.Customized(automatic))throw new Exception("Automatic executable match");
 reminders.SetLimit("game",60);
 reminders.SetLimit("muted",0);
 reminders.SetLimit("long",180);
 for(int i=0;i<49;i++)reminders.Sample(running,day,60);
 reminders.Sample(running,day,59);
 if(reminders.Due(running,day).Count!=0)throw new Exception("Early reminder");
 reminders.Sample(running,day,1);
 if(!reminders.Due(running,day).SequenceEqual(new[]{"game"}))throw new Exception("Game reminder");
}
using(var reminders=new Store(reminderFile)){
 if(reminders.Limit("game")!=60||reminders.Due(running,day).Count!=0)throw new Exception("Restart duplicate");
 for(int m=51;m<=120;m++){
    reminders.Sample(running,day,60);
    var expected=m==110?"browser":m==120?"game,browser":m>=60&&m%15==0?"game":"";
    if(string.Join(",",reminders.Due(running,day))!=expected)throw new Exception($"Wrong alert at {m}");
 }
 reminders.SetLimit("game",1);
 reminders.Sample(running,"2026-12-24",60);
 if(!reminders.Due(running,"2026-12-24").SequenceEqual(new[]{"game"}))throw new Exception("New day");
 reminders.SetLimit("game",null);
 if(reminders.Limit("game")!=120)throw new Exception("Reset");
}
Console.WriteLine("PASS daily reminders, thresholds, overrides, mute, restart, rollover and reset");
using(var local=new Store(path+"/local")){
 local.Record("editor",day,25);
 using var target=new Store(path+"/account");
 local.Transfer(target);
 if(local.Pending()!=0||target.Pending()!=1)throw new Exception("Import failed");
}
List<Row> batch;
using(var first=new Store(path+"/account")){
 batch=first.Batch();
 first.Record("editor",day,5);
}
using var db=new Store(path+"/account");
if(db.Batch()[0]!=batch.Single()||db.Pending()!=2)throw new Exception("Lost or mutated batch");
Console.WriteLine("PASS local import, restart, immutable retry");
if(args.Length==0)return;
using var http=new HttpClient();
async Task<JsonElement> Post(object payload,int expected=200){
 var response=await http.PostAsJsonAsync(args[0],payload);
 var text=await response.Content.ReadAsStringAsync();
 if((int)response.StatusCode!=expected)throw new Exception(text);
 return JsonDocument.Parse(text).RootElement;
}
if(args.Length==3&&args[1]=="android-smoke"){
 var login=Environment.GetEnvironmentVariable("ST_SMOKE")??throw new Exception("No test identity");
 var identity=login+"@example.org";
 var secret=Environment.GetEnvironmentVariable("ST_TEST_PASSWORD")??throw new Exception("No test secret");
 var testToken=(await Post(new{action="register",email=identity,password=secret})).GetProperty("token").GetString();
 using var pc=new Store(path+"/android");
 for(int i=0;i<30;i++)pc.Sample(new[]{"ChatGPT","msedge"},args[2],60);
 for(int i=0;i<31;i++)pc.Sample(new[]{"msedge"},args[2],60);
 pc.Sample(new[]{"msedge"},args[2],1);
 var sample=pc.Batch();
 for(int i=0;i<2;i++)await Post(new{action="sync",token=testToken,rows=sample});
 pc.Ack(sample);
 var check=await Post(new{action="stats",token=testToken,day=args[2],span=1});
 if(check.GetProperty("elapsed").GetInt32()!=pc.Elapsed(args[2],args[2]))throw new Exception("Elapsed mismatch");
 var expected=pc.Stats(args[2],args[2]);
 foreach(var row in check.GetProperty("apps").EnumerateArray())
 if(expected[row.GetProperty("app").GetString()!]!=row.GetProperty("seconds").GetInt32())throw new Exception("App mismatch");
 await Post(new{action="logout",token=testToken});
 Console.WriteLine("PASS real desktop SQLite upload and replay, elapsed 3661s, Edge 3661s and ChatGPT 1800s");
 return;
}
var email=Guid.NewGuid()+"@example.org";
var password=Guid.NewGuid().ToString();
var token=(await Post(new{action="register",email,password})).GetProperty("token").GetString();
var phone=(await Post(new{action="login",email,password})).GetProperty("token").GetString();
await Post(new{action="sync",token,rows=batch});
var rows=db.Batch();
await Post(new{action="sync",token,rows});
db.Ack(rows);
var apps=(await Post(new{action="stats",token=phone,day,span=7})).GetProperty("apps");
if(db.Pending()!=0||apps[0].GetProperty("seconds").GetInt32()!=30)throw new Exception("Wrong total");
var other=(await Post(new{action="register",email=Guid.NewGuid()+"@example.org",password})).GetProperty("token").GetString();
if((await Post(new{action="stats",token=other,day})).GetProperty("apps").GetArrayLength()!=0)throw new Exception("Isolation failed");
await Post(new{action="logout",token});
await Post(new{action="stats",token,day},401);
Console.WriteLine("PASS registration, separate phone login, retry, aggregation, isolation and logout");
db.Sample(new[]{"editor","browser","browser"},day,10);
db.Sample(new[]{"editor"},day,5);
db.Sample(Array.Empty<string>(),day,5);
var stats=db.Stats(day,day);
if(stats["editor"]!=45||stats["browser"]!=10||db.Elapsed(day,day)!=45)throw new Exception("Overlap failed");
await Post(new{action="sync",token=phone,rows=db.Batch()});
var report=await Post(new{action="stats",token=phone,day});
if(report.GetProperty("elapsed").GetInt32()!=45||report.GetProperty("apps")[0].GetProperty("seconds").GetInt32()!=45)throw new Exception("Mobile overlap failed");
await Post(new{action="logout",token=phone});
await Post(new{action="logout",token=other});
Console.WriteLine("PASS overlapping windows, same-app deduplication and synced elapsed time");
