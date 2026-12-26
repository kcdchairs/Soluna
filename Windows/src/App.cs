using System;
using System.IO;
using System.Windows;
using System.Windows.Threading;
using System.Collections.Generic;
using System.Linq;
using Microsoft.Win32;
using Forms=System.Windows.Forms;
using System.Threading;
using System.Windows.Media.Imaging;
[assembly:System.Reflection.AssemblyVersion("0.1.0.0")]
[assembly:System.Reflection.AssemblyInformationalVersion("0.1.0-beta.1")]
[assembly:System.Reflection.AssemblyProduct("Skyfade")]
[assembly:System.Runtime.Versioning.TargetFramework(".NETFramework,Version=v4.8")]
partial class Sky:Application {
 State cfg;
 List<MonitorInfo> screens=new List<MonitorInfo>();
 Forms.NotifyIcon tray;
 SignalWindow signal;
 DispatcherTimer timer=new DispatcherTimer();
 string selected;
 const string Version="0.1.0 Beta 1";
 static void Warn(string message)=>MessageBox.Show(message,"Skyfade",MessageBoxButton.OK,MessageBoxImage.Information);
 static bool Ask(string text)=>MessageBox.Show(text,"Skyfade",MessageBoxButton.YesNo,MessageBoxImage.Question)==MessageBoxResult.Yes;
 static void Safe(Action action){try{action();}catch(Exception ex){Warn(ex.GetBaseException().Message);}}
 [STAThread] public static void Main(string[] args){
  if(args.Length==1&&args[0]=="--self-test"){SelfTest();return;}
  using(var mutex=new Mutex(true,@"Local\Skyfade.Windows.13838",out bool created)){
   if(!created){
    Native.PostMessage((IntPtr)65535,SignalWindow.Signal,IntPtr.Zero,IntPtr.Zero);
    if(args.Length>0&&args[0]!="--tray")Warn("Skyfade 已打开，请在「我的壁纸」点击「导入」选择此合集。");
    return;
   }
   try{var app=new Sky{ShutdownMode=ShutdownMode.OnExplicitShutdown};app.Startup+=(o,e)=>app.Init(args);app.Run();}
   catch(Exception ex){Warn("启动失败："+ex.GetBaseException().Message);}
  }
 }
 static void SelfTest(){
  var log=new List<string>{"Skyfade "+Version,"64 bit: "+Environment.Is64BitProcess,"OS: "+Environment.OSVersion.Version};
  string tmp=Path.Combine(Path.GetTempPath(),"SkyfadeTest-"+Guid.NewGuid().ToString("N"));
  try{
   var app=new Sky{ShutdownMode=ShutdownMode.OnExplicitShutdown};
   app.Startup+=(o,e)=>{
    try{
     Store.Root=tmp;app.cfg=Store.Load();
     using(var ico=System.Drawing.Icon.ExtractAssociatedIcon(Native.Exe))
     using(var bmp=ico.ToBitmap())
     using(var data=new MemoryStream()){
      bmp.Save(data,System.Drawing.Imaging.ImageFormat.Png);data.Position=0;
      var f=Store.Add(data,".png");Decode(Store.PathOf(f),128);
      var album=new Album();album.Items.Add(new Frame{File=f,Minute=360});
      album.Items.Add(new Frame{File=f,Minute=1080});
      Store.Export(album,Path.Combine(tmp,"test.skyfade"));
      app.cfg.Albums.Add(Store.Import(Path.Combine(tmp,"test.skyfade")));
     }
     Store.Save(app.cfg);app.cfg=Store.Load();log.Add("Image and collection: OK");
     app.screens=Native.List();log.Add("Monitors: "+app.screens.Count);
     if(app.screens.Count==0)throw new Exception("No active monitor");
     app.selected=app.screens[0].Id;
     app.win=new Window{Width=1080,Height=760,ShowInTaskbar=false};
     for(int theme=1;theme<=2;theme++){
      app.cfg.Theme=theme;
      for(int page=0;page<5;page++){
       if(page==4)app.Edit(app.cfg.Albums[0]);else{app.page=page;app.Render();}
       app.win.Measure(new Size(1080,760));app.win.Arrange(new Rect(0,0,1080,760));app.win.UpdateLayout();
       log.Add("Theme "+theme+" page "+page+": OK");
      }
     }
     log.Add("PASS - no wallpaper changes tested");
    }catch(Exception ex){log.Add("FAIL: "+ex);}
    finally{app.Shutdown();}
   };
   app.Run();
  }catch(Exception ex){log.Add("FAIL: "+ex);}
  finally{
   try{if(Directory.Exists(tmp))Directory.Delete(tmp,true);}catch(IOException){}
   string file=Path.Combine(Path.GetTempPath(),"Skyfade-test-"+Guid.NewGuid().ToString("N")+".txt");
   File.WriteAllLines(file,log);ProcessReport(file);
  }
 }
 static void ProcessReport(string path){
  try{System.Diagnostics.Process.Start("notepad.exe","\""+path+"\"");}catch{Warn(path);}
 }
 void Init(string[] args){
  cfg=Store.Load();
  Store.Verify=path=>{
   using(var f=File.OpenRead(path)){
    var d=BitmapDecoder.Create(f,BitmapCreateOptions.DelayCreation,BitmapCacheOption.None);
    if(!(d is JpegBitmapDecoder||d is PngBitmapDecoder||d is BmpBitmapDecoder)||d.Frames.Count==0||
      (long)d.Frames[0].PixelWidth*d.Frames[0].PixelHeight>80000000)throw new InvalidDataException("图片格式无效或超过 8000 万像素");
   }
   Decode(path,128);
  };
  var menu=new Forms.ContextMenuStrip();
  menu.Items.Add("打开 Skyfade",null,(o,e)=>Open());
  var pause=menu.Items.Add("暂停切换",null,(o,e)=>Safe(Toggle));
  menu.Opening+=(o,e)=>{pause.Text=cfg.Paused?"恢复切换":"暂停切换";pause.Enabled=cfg.Albums.Count>0;};
  menu.Items.Add("退出",null,(o,e)=>Shutdown());
  tray=new Forms.NotifyIcon{Icon=System.Drawing.Icon.ExtractAssociatedIcon(Native.Exe),Text="Skyfade",ContextMenuStrip=menu,Visible=true};
  tray.DoubleClick+=(o,e)=>Open();
  signal=new SignalWindow{Show=()=>Dispatcher.BeginInvoke(new Action(Open)),RefreshTray=()=>{tray.Visible=false;tray.Visible=true;}};
  Exit+=(o,e)=>{timer.Stop();tray.Visible=false;tray.Dispose();signal.Dispose();};
  timer.Tick+=(o,e)=>Tick();
  SystemEvents.DisplaySettingsChanged+=(o,e)=>Wake();
  SystemEvents.TimeChanged+=(o,e)=>Wake();
  SystemEvents.PowerModeChanged+=(o,e)=>{if(e.Mode==PowerModes.Resume)Wake();};
  SystemEvents.SessionSwitch+=(o,e)=>{if(e.Reason==SessionSwitchReason.SessionUnlock)Wake();};
  if(!cfg.Asked){
   if(Ask("是否在登录 Windows 时启动 Skyfade？\n关闭窗口后，程序会在系统托盘继续运行。"))Safe(()=>Native.Startup=true);
   cfg.Asked=true;Store.Save(cfg);
  }
  Tick();
  if(args.Length==0||args[0]!="--tray"){
   Open();
   if(args.Length>0&&args[0].EndsWith(".skyfade",StringComparison.OrdinalIgnoreCase))Safe(()=>Import(args[0]));
  }
 }
 void Wake()=>Dispatcher.BeginInvoke(new Action(()=>{TimeZoneInfo.ClearCachedData();Tick();}));
 int[] Solar(DateTime now)=>Sun.At(now,cfg.Lat,cfg.Lon,TimeZoneInfo.Local.GetUtcOffset(now.Date.AddHours(12)).TotalMinutes);
 DayPlan Plan(Album a,DateTime now)=>new DayPlan(a,day=>Solar(now.Date.AddDays(day)));
 int[] Times(Album a,DateTime now)=>Plan(a,now).Today;
 Album AlbumFor(string id)=>AlbumFor(cfg,id);
 static Album AlbumFor(State cfg,string id){
  var key=cfg.Independent?cfg.Screens.FirstOrDefault(b=>b.Device==id)?.AlbumId:null;
  return cfg.Albums.FirstOrDefault(a=>a.Id==key)??cfg.Albums.FirstOrDefault(a=>a.Id==cfg.Active)??cfg.Albums.FirstOrDefault();
 }
 string Wallpaper(string id,DateTime now,out DateTime next){
  next=now.Date.AddDays(1);
  var a=AlbumFor(id);if(a==null)return null;
  var plan=Plan(a,now);int minute=(int)now.TimeOfDay.TotalMinutes;
  var path=Store.PathOf(a.Items[plan.Current(minute).Index].File);
  next=now.Date.AddMinutes(plan.Next(minute).Minute);
  if(!File.Exists(path))throw new IOException("缺少壁纸，请重新导入");
  return path;
 }
 void Tick(){
  timer.Stop();DateTime now=DateTime.Now,next=now.Date.AddDays(1);
  try{
   screens=Native.List();
   if(screens.Count==0)throw new Exception("等待显示器连接");
   if(!screens.Any(m=>m.Id==selected))selected=screens[0].Id;
   if(!cfg.Remember&&cfg.Screens.RemoveAll(b=>!screens.Any(m=>m.Id==b.Device))>0)Store.Save(cfg);
   if(!cfg.Paused){
    var errors=new List<string>();
    foreach(var m in screens){
     try{
      var path=Wallpaper(m.Id,now,out var due);
      if(due<next)next=due;
      if(path!=null)Native.Apply(new Dictionary<string,string>{{m.Id,path}});
     }catch(Exception ex){errors.Add(m.Title+"："+ex.GetBaseException().Message);}
    }
    if(errors.Count>0)throw new IOException(string.Join("；",errors));
   }
   tray.Text=cfg.Paused?"Skyfade · 已暂停":"Skyfade · 正在运行";
  }catch(Exception e){
   string status="Skyfade · "+e.GetBaseException().Message;
   if(status.Length>62)status=status.Substring(0,62);
   if(tray.Text!=status)tray.ShowBalloonTip(3000,"Skyfade",status,Forms.ToolTipIcon.Warning);
   tray.Text=status;if(next>now.AddMinutes(2))next=now.AddMinutes(2);
  }
  timer.Interval=TimeSpan.FromSeconds(Math.Max(1,(next-DateTime.Now).TotalSeconds+.25));timer.Start();
  if(win!=null&&page!=4)Render();
 }
 // Persist only after all affected screens accept the user-initiated change.
 void Commit(string editedId=null,string target=null,bool all=false){
  try{
   var before=Store.Load();
   var changes=new Dictionary<string,string>();
   if(!cfg.Paused){
    var now=DateTime.Now;
    var connected=Native.List();
    if(connected.Count==0)throw new IOException("未找到已连接的显示器");
    foreach(var m in connected){
     var a=AlbumFor(m.Id);
     if(a==null)continue;
     if(!all&&m.Id!=target&&!before.Paused&&before.Independent==cfg.Independent&&before.Lat==cfg.Lat&&before.Lon==cfg.Lon&&
        AlbumFor(before,m.Id)?.Id==a.Id&&editedId!=a.Id)continue;
     changes[m.Id]=Wallpaper(m.Id,now,out _);
    }
   }
   if(changes.Count==0)Store.Save(cfg);
   else Native.Apply(changes,()=>Store.Save(cfg));
  }catch{
   cfg=Store.Load();
   if(win!=null&&page!=4)Render();
   throw;
  }
  Tick();
 }
 void Toggle(){if(cfg.Albums.Count==0){Warn("请先新建或导入合集。");return;}cfg.Paused=!cfg.Paused;Commit();}
 void Assign(string device,Album a){
  if(cfg.Independent&&device!=null){
   cfg.Screens.RemoveAll(s=>s.Device==device);
   cfg.Screens.Add(new BindingInfo{Device=device,AlbumId=a.Id});
   if(device==screens.FirstOrDefault()?.Id)cfg.Active=a.Id;
  }else cfg.Active=a.Id;
  cfg.Paused=false;Commit(target:device,all:!cfg.Independent);
 }
 void Import(string file){
  Store.Import(file,a=>{cfg.Albums.Add(a);try{Store.Save(cfg);}catch{cfg.Albums.Remove(a);throw;}});Go(0);
 }
}
