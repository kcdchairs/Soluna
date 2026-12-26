using System;
using System.Collections.Generic;
using System.Runtime.InteropServices;
using System.Linq;
using Microsoft.Win32;
using System.Windows.Forms;
using System.IO;
[StructLayout(LayoutKind.Sequential)]
public struct Bounds{public int Left,Top,Right,Bottom; public int W=>Right-Left;public int H=>Bottom-Top;}
[ComImport,Guid("B92B56A9-8B55-4E14-9A89-0199BBB6F93B"),InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
interface IDesktopWallpaper {
 void SetWallpaper([MarshalAs(UnmanagedType.LPWStr)]string device,[MarshalAs(UnmanagedType.LPWStr)]string file);
 [return:MarshalAs(UnmanagedType.LPWStr)]string GetWallpaper([MarshalAs(UnmanagedType.LPWStr)]string device);
 [return:MarshalAs(UnmanagedType.LPWStr)]string GetMonitorDevicePathAt(uint index);
 uint GetMonitorDevicePathCount();
 Bounds GetMonitorRECT([MarshalAs(UnmanagedType.LPWStr)]string device);
}
class MonitorInfo {
 public string Id;
 public Bounds Area;
 public string Title;
 public string Label=>Title+"   "+Area.W+" × "+Area.H;
}
static class Native {
 static IDesktopWallpaper Desktop=>(IDesktopWallpaper)Activator.CreateInstance(Type.GetTypeFromCLSID(new Guid("C2CF3110-460E-4FC1-B9D0-8A1C0C9CC4BD")));
 public static List<MonitorInfo> List(){
  var list=new List<MonitorInfo>();var d=Desktop;
  try{
   uint count=d.GetMonitorDevicePathCount();
   for(uint i=0;i<count;i++){
    string id=d.GetMonitorDevicePathAt(i);
    try{
     var rect=d.GetMonitorRECT(id);
     if(rect.W>0&&rect.H>0)list.Add(new MonitorInfo{Id=id,Area=rect});
    }catch(COMException){}
   }
  }finally{Marshal.FinalReleaseComObject(d);}
  list=list.OrderBy(m=>m.Area.Left!=0||m.Area.Top!=0).ToList();
  for(int i=0;i<list.Count;i++)list[i].Title=(i==0?"主显示器 ":"显示器 ")+(i+1);
  return list;
 }
 public static void Apply(Dictionary<string,string> changes,Action save=null){
  var d=Desktop;var old=new Dictionary<string,string>();
  try{
   foreach(var p in changes){
    string last=d.GetWallpaper(p.Key);
    if(string.Equals(last,p.Value,StringComparison.OrdinalIgnoreCase))continue;
    d.SetWallpaper(p.Key,p.Value);old[p.Key]=last;
   }
   save?.Invoke();
  }catch{
   foreach(var p in old)try{if(File.Exists(p.Value))d.SetWallpaper(p.Key,p.Value);}catch(COMException){}
   throw;
  }finally{Marshal.FinalReleaseComObject(d);}
 }
 const string Run=@"Software\Microsoft\Windows\CurrentVersion\Run";
 public static string Exe=>System.Diagnostics.Process.GetCurrentProcess().MainModule.FileName;
 public static bool Startup{
  get{using(var k=Registry.CurrentUser.OpenSubKey(Run))return k?.GetValue("Skyfade")!=null;}
  set{using(var k=Registry.CurrentUser.CreateSubKey(Run)){
    if(value)k.SetValue("Skyfade","\""+Exe+"\" --tray");else k.DeleteValue("Skyfade",false);
  }}
 }
 public static void Associate(){
  using(var k=Registry.CurrentUser.CreateSubKey(@"Software\Classes\.skyfade")){
   if(k.GetValue(null)==null)k.SetValue(null,"Skyfade.Collection");
  }
  using(var k=Registry.CurrentUser.CreateSubKey(@"Software\Classes\Skyfade.Collection\shell\open\command"))
   k.SetValue(null,"\""+Exe+"\" \"%1\"");
 }
 [DllImport("user32.dll",CharSet=CharSet.Unicode)] public static extern int RegisterWindowMessage(string name);
 [DllImport("user32.dll")] public static extern bool PostMessage(IntPtr w,int msg,IntPtr wp,IntPtr lp);
}
class SignalWindow:NativeWindow,IDisposable{
 public static readonly int Signal=Native.RegisterWindowMessage("Skyfade.Open.072d4b89");
 readonly int explorer=Native.RegisterWindowMessage("TaskbarCreated");
 public Action Show,RefreshTray;
 public SignalWindow(){CreateHandle(new CreateParams{Caption="Skyfade notifications"});}
 protected override void WndProc(ref Message m){
  if(m.Msg==Signal)Show?.Invoke();
  if(m.Msg==explorer)RefreshTray?.Invoke();
  base.WndProc(ref m);
 }
 public void Dispose()=>DestroyHandle();
}
