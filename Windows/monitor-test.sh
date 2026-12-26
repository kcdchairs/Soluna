#!/bin/bash
# Compile the production scheduling and apply methods against an in-memory desktop.
set -eu
cd "$(dirname "$0")"
cat > monitor.generated.cs <<'CS'
using System;
using System.IO;
using System.Collections.Generic;
using System.Linq;
using System.Runtime.InteropServices;
class Probe {
 class Monitor { public string Id; public string Title=>Id; }
 class DesktopMock {
  public readonly Dictionary<string,string> paths=new Dictionary<string,string>();
  public string refusal;
  public string GetWallpaper(string device)=>paths.TryGetValue(device,out var value)?value:null;
  public void SetWallpaper(string device,string path){
   if(device==refusal)throw new COMException("simulated refusal");
   paths[device]=path;
  }
 }
 static class Native {
  public static DesktopMock Desktop=new DesktopMock();
  public static List<Monitor> List()=>new List<Monitor>{new Monitor{Id="main"},new Monitor{Id="second"}};
CS
sed -n '/ public static void Apply(/,/^ }$/p' src/Native.cs | sed 's/Marshal.FinalReleaseComObject(d);//' >> monitor.generated.cs
cat >> monitor.generated.cs <<'CS'
 }
 class Dummy{public string Text;public TimeSpan Interval; public void Stop(){}public void Start(){}public void ShowBalloonTip(int t,string a,string b,Forms.ToolTipIcon x){}}
 class Forms{public enum ToolTipIcon{Warning}}
 Dummy timer=new Dummy(),tray=new Dummy();
 object win=null;int page=0;string selected;void Render(){}void Warn(string s){}
 State cfg;List<Monitor> screens=Native.List();
CS
sed -n '/^ int\[\] Solar/,/^ void Import/{ /^ void Import/!p; }' src/App.cs >> monitor.generated.cs
cat >> monitor.generated.cs <<'CS'
 static void Check(bool v){if(!v)throw new Exception("monitor check failed");}
 static void Main(){
  Store.Root=Path.Combine(Path.GetTempPath(),"sf-monitor-"+Guid.NewGuid());
  try{new Probe().Run();}finally{Directory.Delete(Store.Root,true);}
 }
 void Run(){
  cfg=Store.Load();cfg.Independent=true;
  var d=Native.Desktop;
  var bytes=File.ReadAllBytes("icon.png");
  string one=Store.Add(new MemoryStream(bytes),".png"),two=Store.Add(new MemoryStream(bytes),".bmp");
  var a=new Album{Items={new Frame{File=one}}};
  var b=new Album{Items={new Frame{File=two}}};
  cfg.Albums.Add(a);cfg.Albums.Add(b);Store.Save(cfg);
  Assign("main",a);Assign("second",b);
  string x=Store.PathOf(one),y=Store.PathOf(two);
  Check(d.paths["main"]==x&&d.paths["second"]==y);
  File.Move(y,y+".held");d.paths["main"]="outdated";Tick();
  Check(d.paths["main"]==x&&tray.Text.Contains("second"));
  File.Move(y+".held",y);Tick();
  File.Move(x,x+".held");d.paths["second"]="outdated";Tick();
  Check(d.paths["second"]==y&&tray.Text.Contains("main"));
  File.Move(x+".held",x);Tick();
  d.refusal="main";d.paths["main"]="outdated";d.paths["second"]="outdated";Tick();
  Check(d.paths["second"]==y);
  d.refusal=null;Tick();
  d.refusal="main";
  try{Assign("main",b);throw new Exception("accepted failed change");}catch(COMException){}
  Check(cfg.Active==a.Id&&Store.Load().Active==a.Id&&d.paths["main"]==x);
  d.refusal="second";
  cfg.Screens.Clear();cfg.Independent=false;cfg.Active=b.Id;d.paths["second"]=x;
  try{Commit();throw new Exception("accepted partial change");}catch(COMException){}
  Check(d.paths["main"]==x&&cfg.Independent&&Store.Load().Independent);
  d.refusal=null;
  try{Native.Apply(new Dictionary<string,string>{{"main",y}},()=>throw new IOException());throw new Exception("missed disk failure");}catch(IOException){}
  Check(d.paths["main"]==x);
  Console.WriteLine("OK: both monitor failure directions, Windows refusal, partial apply and persistence rollback");
 }
}
CS
sdk/dotnet microsoft.net.compilers.toolset/tasks/netcore/bincore/csc.dll -nologo -noconfig -nostdlib @core.rsp src/Core.cs monitor.generated.cs -out:monitor.dll
sdk/dotnet exec --runtimeconfig test.runtimeconfig.json monitor.dll
