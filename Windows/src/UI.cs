using System;
using System.IO;
using System.Linq;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Media;
using System.Windows.Media.Imaging;
using System.Windows.Input;
using System.Windows.Threading;
using System.Collections.Generic;
using System.Device.Location;
using Microsoft.Win32;
using System.Diagnostics;
using System.Globalization;
using System.Windows.Markup;

partial class Sky {
 Window win; StackPanel body; int page;
 Album draft; string original;
 DispatcherTimer play;
 bool dark;
 Brush ink,sub,bg,card,accent,border;
 static Brush ColorOf(string hex)=>(Brush)new BrushConverter().ConvertFromString(hex);
 static readonly ControlTemplate ButtonStyle=(ControlTemplate)XamlReader.Parse(
 @"<ControlTemplate xmlns='http://schemas.microsoft.com/winfx/2006/xaml/presentation' TargetType='Button'>
 <Border Background='{TemplateBinding Background}' BorderBrush='{TemplateBinding BorderBrush}' BorderThickness='1' CornerRadius='5' Padding='{TemplateBinding Padding}'><ContentPresenter VerticalAlignment='Center' HorizontalAlignment='Center'/></Border>
 <ControlTemplate.Triggers><Trigger Property='IsMouseOver' Value='True'><Setter Property='Opacity' Value='0.76'/></Trigger><Trigger Property='IsKeyboardFocused' Value='True'><Setter Property='BorderBrush' Value='#2587df'/></Trigger></ControlTemplate.Triggers></ControlTemplate>");
 void Open(){
  if(win!=null){win.WindowState=WindowState.Normal;win.Activate();return;}
  win=new Window{Title="Skyfade",Width=Math.Min(1100,SystemParameters.WorkArea.Width),Height=Math.Min(780,SystemParameters.WorkArea.Height),MinWidth=880,MinHeight=560,WindowStartupLocation=WindowStartupLocation.CenterScreen,FontFamily=new FontFamily("Microsoft YaHei UI"),FontSize=14};
  win.Closing+=(o,e)=>{if(page==4&&!Ask("放弃未保存的编辑并关闭窗口？"))e.Cancel=true;};
  win.Closed+=(o,e)=>{play?.Stop();play=null;draft=null;win=null;body=null;page=0;Dispatcher.BeginInvoke(DispatcherPriority.ApplicationIdle,new Action(()=>GC.Collect()));};
  MainWindow=win;Render();win.Show();
 }
 void Go(int i){
  if(page==4&&draft!=null&&!Ask("放弃未保存的编辑？"))return;
  draft=null;page=i;Render();
 }
 TextBlock Text(string s,double size=14,bool bold=false,Brush brush=null)=>new TextBlock{Text=s,FontSize=size,FontWeight=bold?FontWeights.SemiBold:FontWeights.Normal,Foreground=brush??ink,VerticalAlignment=VerticalAlignment.Center,Margin=new Thickness(5,4,5,4),TextTrimming=TextTrimming.CharacterEllipsis};
 Button Btn(string s,Action act,bool primary=false){
  var b=new Button{Content=s,Background=primary?accent:card,Foreground=primary?(dark?Brushes.Black:Brushes.White):ink,BorderBrush=primary?accent:border,Padding=new Thickness(14,7,14,7),Margin=new Thickness(4),VerticalAlignment=VerticalAlignment.Center,Template=ButtonStyle,Cursor=Cursors.Hand};
  b.Click+=(o,e)=>Safe(act);return b;
 }
 ComboBox Pick(string[] list,int index,Action<int> act,double width=145){
  var c=new ComboBox{ItemsSource=list,SelectedIndex=index,Width=width,Margin=new Thickness(4),Padding=new Thickness(8,6,8,6),VerticalAlignment=VerticalAlignment.Center,Foreground=Brushes.Black};
  c.SelectionChanged+=(o,e)=>{if(c.SelectedIndex>=0)Safe(()=>act(c.SelectedIndex));};return c;
 }
 StackPanel Stack(params UIElement[] elements){
  var p=new StackPanel();foreach(var e in elements)p.Children.Add(e);return p;
 }
 StackPanel Row(params UIElement[] elements){var p=Stack(elements);p.Orientation=Orientation.Horizontal;p.VerticalAlignment=VerticalAlignment.Center;return p;}
 DockPanel Split(UIElement left,params UIElement[] right){
  var d=new DockPanel();var row=Row(right);DockPanel.SetDock(row,Dock.Right);d.Children.Add(row);d.Children.Add(left);return d;
 }
 Border Card(UIElement element,bool active=false)=>new Border{CornerRadius=new CornerRadius(7),BorderThickness=new Thickness(1),Background=card,BorderBrush=active?accent:border,Padding=new Thickness(12),Margin=new Thickness(0,4,0,4),Child=element};
 void Add(UIElement e)=>body.Children.Add(e);
 void Head(string title,params UIElement[] buttons){
  var h=Split(Text(title,27,true),buttons);h.Margin=new Thickness(0,0,0,18);Add(h);
 }
 void Section(string title){var t=Text(title,18,true);t.Margin=new Thickness(2,20,0,8);Add(t);}
 static string Clock(int t)=>((t+1440)%1440/60).ToString("00")+":"+((t+1440)%1440%60).ToString("00");
 static BitmapImage Decode(string path,int width){
  using(var s=File.OpenRead(path)){
   var bmp=new BitmapImage();bmp.BeginInit();bmp.CacheOption=BitmapCacheOption.OnLoad;var decoder=BitmapDecoder.Create(s,BitmapCreateOptions.DelayCreation,BitmapCacheOption.None);
   var image=decoder.Frames[0];
   if(image.PixelHeight>image.PixelWidth*2L)bmp.DecodePixelHeight=width*2;
   else bmp.DecodePixelWidth=Math.Min(width,image.PixelWidth);
   s.Position=0;bmp.StreamSource=s;bmp.EndInit();bmp.Freeze();return bmp;
  }
 }
 string Cache=>Path.Combine(Store.Root,"Thumbs");
 ImageSource Picture(Frame f,int width){
  try{
   if(width>400)return Decode(Store.PathOf(f.File),width);
   string path=Path.Combine(Cache,f.File+".jpg");
   if(File.Exists(path))return Decode(path,width);
   var img=Decode(Store.PathOf(f.File),360);
   Directory.CreateDirectory(Cache);
   var enc=new JpegBitmapEncoder();enc.Frames.Add(BitmapFrame.Create(img));Store.Write(path,s=>enc.Save(s));return img;
  }catch{return null;}
 }
 Border Photo(Frame f,double w,double h){
  var b=new Border{Height=h,CornerRadius=new CornerRadius(6),Background=new ImageBrush(Picture(f,w>0&&w<400?320:1050)){Stretch=Stretch.UniformToFill}};
  if(w>0)b.Width=w;return b;
 }
 void Render(){
  play?.Stop();play=null;
  dark=cfg.Theme==2||cfg.Theme==0&&Equals(Registry.GetValue(@"HKEY_CURRENT_USER\Software\Microsoft\Windows\CurrentVersion\Themes\Personalize","AppsUseLightTheme",1),0);
  bg=ColorOf(dark?"#212225":"#F4F6FC");card=ColorOf(dark?"#2D2E31":"#FFFFFF");ink=ColorOf(dark?"#F5F6F8":"#17191C");sub=ColorOf(dark?"#BEC1C9":"#565960");accent=ColorOf(dark?"#65CBFF":"#0067C0");border=ColorOf(dark?"#46474C":"#DFE2E8");
  win.Background=bg;win.Foreground=ink;
  var layout=new DockPanel();var nav=new DockPanel{Width=178,Background=ColorOf(dark?"#1B1C20":"#E9EEF8"),LastChildFill=false};
  string[] labels={"我的壁纸","时间计划","显示器","设置"};
  string[] icons={"\uEB9F","\uE823","\uE7F4","\uE713"};
  for(int i=0;i<4;i++){
   int idx=i;var b=Btn("",()=>Go(idx));var glyph=Text(icons[i],17);glyph.FontFamily=new FontFamily("Segoe MDL2 Assets");
   b.Content=Row(glyph,Text(labels[i],15));b.HorizontalContentAlignment=HorizontalAlignment.Left;
   b.Margin=new Thickness(8,8,8,3);b.Background=(page==i||page==4&&i==0)?card:Brushes.Transparent;
   b.BorderBrush=(page==i||page==4&&i==0)?accent:Brushes.Transparent;
   DockPanel.SetDock(b,i==3?Dock.Bottom:Dock.Top);nav.Children.Add(b);
  }
  layout.Children.Add(nav);body=Stack();body.Margin=new Thickness(27,24,27,32);
  layout.Children.Add(new ScrollViewer{Content=body,VerticalScrollBarVisibility=ScrollBarVisibility.Auto,HorizontalScrollBarVisibility=ScrollBarVisibility.Disabled});win.Content=layout;
  switch(page){case 0:Home();break;case 1:Schedule();break;case 2:Displays();break;case 3:Settings();break;case 4:Editor();break;}
 }
 ComboBox Screens()=>Pick(screens.Select(s=>s.Title).ToArray(),screens.FindIndex(m=>m.Id==selected),i=>{selected=screens[i].Id;Render();});
 void Home(){
  Head("我的壁纸",Btn("导入合集",()=>{var d=new OpenFileDialog{Filter="Skyfade|*.skyfade"};if(d.ShowDialog()==true)Import(d.FileName);}),Btn("＋ 新建合集",()=>Edit(null),true));
  var a=AlbumFor(selected);
  if(a==null){
   Add(Card(Stack(Text("创建你的第一套昼夜壁纸",21,true),Text("拖入 JPG、PNG 或 BMP 图片，按时间自动切换。",14,false,sub),Btn("选择图片",()=>{Edit(null);Choose();},true))));
   DropArea(body);return;
  }
  var now=DateTime.Now;var plan=Plan(a,now);int ix=plan.Current((int)now.TimeOfDay.TotalMinutes).Index;var ts=plan.Events.Where(e=>e.Minute>=0&&e.Minute<1440).Select(e=>e.Minute);
  var cover=Photo(a.Items[ix],-1,184);
  var options=Stack(Text(a.Name,19,true),Text(a.Items.Count+" 张图片",13,false,sub),Row(Screens(),Btn(cfg.Paused?"启用切换":"暂停切换",Toggle,true)),Btn("编辑合集",()=>Edit(a)));
  options.Margin=new Thickness(16,0,0,0);Add(Split(cover,options));
  Add(Card(Split(Text("今日计划    "+string.Join("    ",ts.Select(Clock)),15),Btn("全天预览",()=>Edit(a)),Btn("时间计划",()=>Go(1)))));
  Section("壁纸合集");
  var wrap=new WrapPanel{ItemWidth=240};Add(wrap);
  foreach(var item in cfg.Albums){
   var tile=Card(Stack(Photo(item.Items[0],202,108),Text(item.Name,15,true),Row(Btn("应用",()=>Assign(selected,item),true),Btn("编辑",()=>Edit(item)),Btn("···",()=>More(item)))),item.Id==a.Id);
   tile.Margin=new Thickness(0,3,10,9);wrap.Children.Add(tile);
  }
  DropArea(body);
 }
 void DropArea(FrameworkElement area){
  area.AllowDrop=true;area.Drop+=(o,e)=>Safe(()=>{
   var paths=e.Data.GetData(DataFormats.FileDrop) as string[];if(paths==null)return;
   if(page!=4){if(paths.Length==1&&paths[0].EndsWith(".skyfade",StringComparison.OrdinalIgnoreCase)){Import(paths[0]);return;}Edit(null);}
   AddFiles(paths);
  });
 }
 void More(Album a){
  var menu=new ContextMenu();
  void Entry(string title,Action act){var m=new MenuItem{Header=title};m.Click+=(o,e)=>Safe(act);menu.Items.Add(m);}
  Entry("导出合集",()=>{
   var d=new SaveFileDialog{Filter="Skyfade|*.skyfade",FileName="Skyfade.skyfade",DefaultExt=".skyfade"};
   if(d.ShowDialog()==true)Store.Export(a,d.FileName);
  });
  Entry("移除合集",()=>{
   if(!Ask("移除「"+a.Name+"」？保留本地图片。如该合集正在使用，将暂停自动切换。"))return;
   if(screens.Any(m=>AlbumFor(m.Id)==a))cfg.Paused=true;
   cfg.Albums.Remove(a);cfg.Screens.RemoveAll(b=>b.AlbumId==a.Id);
   if(cfg.Active==a.Id)cfg.Active=cfg.Albums.FirstOrDefault()?.Id;
   Commit();
  });
  menu.IsOpen=true;
 }
 readonly string[] rules={"固定时间","日出前","日出后","日落前","日落后"};
 int cursor,dragIndex=-1;
 void Edit(Album a){
  original=a?.Id;draft=a==null?new Album():new Album{Id=a.Id,Name=a.Name,Items=a.Items.Select(f=>f.Copy()).ToList()};
  cursor=(int)DateTime.Now.TimeOfDay.TotalMinutes;page=4;Render();
 }
 void Choose(){
  var d=new OpenFileDialog{Multiselect=true,Filter="图片|*.jpeg;*.jpg;*.png;*.bmp"};if(d.ShowDialog()==true)AddFiles(d.FileNames);
 }
 void AddFiles(string[] paths){
  if(paths.Length==0)return;
  if(paths.Length+draft.Items.Count>144)throw new Exception("单套最多 144 张");
  var added=new List<Frame>();
  foreach(string path in paths)using(var s=File.OpenRead(path))added.Add(new Frame{File=Store.Add(s,Path.GetExtension(path))});
  int n=draft.Items.Count;draft.Items.AddRange(added);
  if(n==0)Auto();else for(int i=n;i<draft.Items.Count;i++)draft.Items[i].Minute=Math.Min(1439,Times(draft,DateTime.Now)[i-1]+60);
  Render();
 }
 void Auto(){
  int n=draft.Items.Count;
  for(int i=0;i<n;i++){draft.Items[i].Rule=0;draft.Items[i].Minute=360+i*1080/n;}
 }
 void SaveAlbum(){
  draft.Name=draft.Name.Trim();draft.Validate();
  int index=cfg.Albums.FindIndex(a=>a.Id==original);
  if(index<0)cfg.Albums.Add(draft);else cfg.Albums[index]=draft;
  Commit(original);
  draft=null;page=0;Render();
 }
 void Editor(){
  var name=new TextBox{Text=draft.Name,MaxLength=80,Padding=new Thickness(8),Width=260,VerticalContentAlignment=VerticalAlignment.Center};
  name.TextChanged+=(o,e)=>draft.Name=name.Text;
  var inputs=new List<TextBox>();
  Head(original==null?"新建合集":"编辑合集",Btn("取消",()=>Go(0)),Btn("保存",()=>{
   if(inputs.Any(t=>t.Tag!=null))throw new Exception("请检查红色输入框。固定时间用 HH:mm，偏移量填分钟数。");
   SaveAlbum();
  },true));
  Add(Row(Text("合集名称   "),name));DropArea(body);
  var list=draft.Items;
  if(list.Count==0){Add(Card(Stack(Text("拖入图片，或点击下方按钮添加",18),Btn("＋ 添加图片",Choose,true))));return;}
  var preview=new Border{Height=176,Margin=new Thickness(0,14,0,8),CornerRadius=new CornerRadius(7)};Add(preview);
  var slider=new Slider{Minimum=0,Maximum=1439,Value=cursor,IsMoveToPointEnabled=true,VerticalAlignment=VerticalAlignment.Center};
  var stamp=Text(Clock(cursor));var nodes=new Canvas{Height=34};
  var clock=new DispatcherTimer{Interval=TimeSpan.FromMilliseconds(120)};play=clock;
  var start=Btn("▶  全天预览",()=>{});start.Click+=(o,e)=>{clock.IsEnabled=!clock.IsEnabled;start.Content=clock.IsEnabled?"Ⅱ  暂停":"▶  全天预览";};
  clock.Tick+=(o,e)=>slider.Value=(cursor+8)%1440;
  Add(Split(slider,stamp,start));Add(Split(nodes,new Border{Width=170}));
  var shown=new List<TextBlock>();var tiles=new List<Border>();
  var note=Text("固定时间用 HH:mm，偏移量用分钟。拖动缩略图调整图片顺序，保留时段。",13,false,sub);
  int active=-1;
  void Refresh(bool marks){
   if(draft==null||draft.Items!=list||list.Count!=shown.Count||list.Count==0||play!=clock)return;
   var plan=Plan(draft,DateTime.Now);var ts=plan.Today;int ix=plan.Current(cursor).Index;stamp.Text=Clock(cursor);
   if(active!=ix){
    active=ix;preview.Background=new ImageBrush(Picture(list[ix],1000)){Stretch=Stretch.UniformToFill};
    for(int j=0;j<tiles.Count;j++)tiles[j].BorderBrush=j==ix?accent:border;
   }
   if(!marks)return;
   nodes.Children.Clear();double edge=-100;
   for(int j=0;j<ts.Length;j++)shown[j].Text=ts[j]<0?"—":Clock(ts[j]);
   foreach(var entry in plan.Events.Where(ev=>ev.Minute>=0&&ev.Minute<1440)){
    double x=entry.Minute/1440.0*Math.Max(0,nodes.ActualWidth-16);
    int t=entry.Minute;var mark=Text(x-edge>=46?"● "+Clock(t):"●",11,false,accent);
    if(x-edge>=46)edge=x;mark.ToolTip=Clock(t);mark.Cursor=Cursors.Hand;mark.MouseLeftButtonDown+=(o,e)=>slider.Value=t;
    Canvas.SetLeft(mark,x);nodes.Children.Add(mark);
   }
  }
  Add(Split(Text("壁纸与时间",18,true),Btn("自动分配",()=>{if(Ask("重新分配全部切换时间？")){Auto();Render();}}),Btn("＋ 添加图片",Choose,true)));
  Add(note);
  for(int j=0;j<list.Count;j++){
   int i=j;var f=list[i];var pic=Photo(f,94,48);pic.Cursor=Cursors.SizeAll;
   pic.MouseMove+=(o,e)=>{if(e.LeftButton==MouseButtonState.Pressed){
    dragIndex=i;try{DragDrop.DoDragDrop(pic,new DataObject(DataFormats.Text,"Skyfade"),DragDropEffects.Move);}finally{dragIndex=-1;}
   }};
   var input=new TextBox{Width=70,Text=f.Rule==0?Clock(f.Minute):f.Minute.ToString(),Padding=new Thickness(6),VerticalAlignment=VerticalAlignment.Center};
   inputs.Add(input);
   input.TextChanged+=(o,e)=>{
    int v;
    if(f.Rule==0&&TimeSpan.TryParseExact(input.Text,@"hh\:mm",CultureInfo.InvariantCulture,out var time))v=(int)time.TotalMinutes;
    else if(f.Rule==0||!int.TryParse(input.Text,out v)||v<0||v>=1440){input.Tag=true;input.Background=Brushes.LightPink;return;}
    input.Tag=null;input.Background=Brushes.White;f.Minute=v;Refresh(true);
   };
   var rule=Pick(rules,f.Rule,k=>{if(k==0||f.Rule==0)f.Minute=k==0?Math.Max(0,Times(draft,DateTime.Now)[i]):30;f.Rule=k;Render();},108);
   var when=Text("",14,true,accent);shown.Add(when);
   var tile=Card(Split(Row(pic,Text("  "+(i+1))),rule,input,Text(f.Rule==0?"时刻":"分钟",12,false,sub),Text("今日生效",12),when,Btn("×",()=>{list.RemoveAt(i);Render();})));
   tile.AllowDrop=true;tile.Drop+=(o,e)=>{if(dragIndex>=0&&dragIndex<list.Count){
    e.Handled=true;draft.MovePicture(dragIndex,i);Render();
   }};
   tiles.Add(tile);Add(tile);
  }
  nodes.SizeChanged+=(o,e)=>Refresh(true);slider.ValueChanged+=(o,e)=>{cursor=(int)slider.Value;Refresh(false);};Refresh(true);
 }
 static readonly Dictionary<string,double[]> cities=new Dictionary<string,double[]>{
 {"北京",new[]{39.90,116.41}},{"上海",new[]{31.23,121.47}},{"广州",new[]{23.13,113.26}},{"深圳",new[]{22.54,114.06}},
 {"天津",new[]{39.08,117.20}},{"重庆",new[]{29.56,106.55}},{"香港",new[]{22.32,114.17}},{"澳门",new[]{22.20,113.54}},
 {"杭州",new[]{30.27,120.16}},{"南京",new[]{32.06,118.80}},{"苏州",new[]{31.30,120.59}},{"成都",new[]{30.57,104.07}},
 {"武汉",new[]{30.59,114.31}},{"长沙",new[]{28.23,112.94}},{"西安",new[]{34.34,108.94}},{"郑州",new[]{34.75,113.62}},
 {"石家庄",new[]{38.04,114.51}},{"济南",new[]{36.65,117.12}},{"青岛",new[]{36.07,120.38}},{"太原",new[]{37.87,112.55}},
 {"哈尔滨",new[]{45.80,126.54}},{"长春",new[]{43.82,125.32}},{"沈阳",new[]{41.81,123.43}},{"大连",new[]{38.91,121.61}},
 {"南昌",new[]{28.68,115.86}},{"福州",new[]{26.07,119.30}},{"厦门",new[]{24.48,118.09}},{"合肥",new[]{31.82,117.23}},
 {"兰州",new[]{36.06,103.83}},{"西宁",new[]{36.62,101.78}},{"银川",new[]{38.49,106.23}},{"呼和浩特",new[]{40.84,111.75}},
 {"乌鲁木齐",new[]{43.83,87.62}},{"拉萨",new[]{29.65,91.12}},{"昆明",new[]{25.04,102.71}},{"贵阳",new[]{26.65,106.63}},
 {"海口",new[]{20.04,110.20}},{"南宁",new[]{22.82,108.37}},{"台北",new[]{25.03,121.57}},{"宁波",new[]{29.87,121.55}}
 };
 async void Locate(){
  if(!Ask("使用 Windows 定位一次？经纬度仅保存在本机，用于计算日出日落。选择城市会替换定位结果。"))return;
  try{
   var pos=await System.Threading.Tasks.Task.Run(()=>{
    using(var g=new GeoCoordinateWatcher(GeoPositionAccuracy.Default)){
     if(!g.TryStart(false,TimeSpan.FromSeconds(12)))return null;
     return g.Position.Location;
    }
   });
   if(pos==null||pos.IsUnknown){Warn("定位不可用，请检查系统权限或手动选择城市。");return;}
   cfg.Lat=pos.Latitude;cfg.Lon=pos.Longitude;cfg.City="自动定位";Safe(()=>Commit());
  }catch(Exception ex){Warn(ex.Message);}
 }
 void Schedule(){
  Head("时间计划",Screens());
  var a=AlbumFor(selected);var now=DateTime.Now;int ix=0,nextIndex=0;int[] ts=null;
  if(a!=null){
   var plan=Plan(a,now);ts=plan.Today;
   int minute=(int)now.TimeOfDay.TotalMinutes;
   ix=plan.Current(minute).Index;var next=plan.Next(minute);nextIndex=next.Index;
   var hero=Photo(a.Items[ix],-1,163);
   hero.Child=new Border{VerticalAlignment=VerticalAlignment.Bottom,Background=ColorOf("#99000000"),Padding=new Thickness(9),Child=Split(Text(a.Name+"    "+(cfg.Paused?"已暂停":"下一次切换  "+(next.Minute>=1440?"明天 ":"")+Clock(next.Minute)),17,true,Brushes.White),Btn(cfg.Paused?"恢复切换":"暂停切换",Toggle,true))};
   Add(hero);
  }
  Section("位置与日照");
  var solar=Solar(now);var names=cities.Keys.ToArray();
  Add(Card(Stack(Split(Text("位置来源    "+cfg.City),Pick(names,Array.IndexOf(names,cfg.City),i=>{
    cfg.City=names[i];var xy=cities[cfg.City];cfg.Lat=xy[0];cfg.Lon=xy[1];Commit();
   }),Btn("自动定位",Locate)),Text(solar==null?"今日无日出或日落，暂用 06:00 / 18:00":"日出   "+Clock(solar[0])+"          日落   "+Clock(solar[1])+"      ·  电脑本地时间",14,false,sub))));
  if(a==null){Add(Text("请先创建壁纸合集。"));return;}
  Add(Split(Text("今日计划",18,true),Btn("编辑合集",()=>Edit(a))));
  for(int i=0;i<a.Items.Count;i++){
   var f=a.Items[i];string rule=rules[f.Rule]+(f.Rule==0?" "+Clock(f.Minute):" "+f.Minute+" 分钟");
   Add(Card(Split(Row(Photo(f,92,48),Text("   "+rule)),Text(ts[i]<0?"—":Clock(ts[i]),16,true),Text(i==ix?(cfg.Paused?"已暂停":"当前时段"):i==nextIndex?"下一张":"          ",14,false,i==ix?accent:sub)),i==ix));
  }
 }
 void Identify(){
  foreach(var m in screens){
   var pop=new Window{Width=168,Height=115,WindowStyle=WindowStyle.None,ResizeMode=ResizeMode.NoResize,Topmost=true,ShowActivated=false,ShowInTaskbar=false,Background=bg,Content=Text(m.Title,21,true)};
   var dpi=VisualTreeHelper.GetDpi(win);pop.Left=(m.Area.Left+m.Area.W/2)/dpi.DpiScaleX-84;pop.Top=(m.Area.Top+m.Area.H/2)/dpi.DpiScaleY-58;
   pop.Show();var hide=new DispatcherTimer{Interval=TimeSpan.FromSeconds(3)};hide.Tick+=(o,e)=>{hide.Stop();pop.Close();};hide.Start();
  }
 }
 void Displays(){
  Head("显示器",Btn("识别显示器",Identify));
  Add(Card(Split(Text("壁纸模式",16,true),Btn("同步模式",()=>{cfg.Independent=false;Commit();},!cfg.Independent),Btn("独立模式",()=>{cfg.Independent=true;Commit();},cfg.Independent))));
  if(screens.Count==0){Add(Text("未检测到显示器"));return;}
  var canvas=new Canvas();
  int left=screens.Min(x=>x.Area.Left),top=screens.Min(x=>x.Area.Top);
  double scale=Math.Min(625.0/(screens.Max(x=>x.Area.Right)-left),240.0/(screens.Max(x=>x.Area.Bottom)-top));
  canvas.Width=(screens.Max(x=>x.Area.Right)-left)*scale;canvas.Height=(screens.Max(x=>x.Area.Bottom)-top)*scale;canvas.Margin=new Thickness(0,23,0,6);
  foreach(var m in screens){
   var a=AlbumFor(m.Id);var now=DateTime.Now;
   var monitor=new Border{Width=m.Area.W*scale,Height=m.Area.H*scale,BorderThickness=new Thickness(3),BorderBrush=m.Id==selected?accent:ink,Background=card,Cursor=Cursors.Hand};
   if(a!=null)monitor.Background=new ImageBrush(Picture(a.Items[Plan(a,now).Current((int)now.TimeOfDay.TotalMinutes).Index],360)){Stretch=Stretch.UniformToFill};
   var num=Text((screens.IndexOf(m)+1).ToString(),34,true,Brushes.White);
   monitor.Child=new Border{HorizontalAlignment=HorizontalAlignment.Center,VerticalAlignment=VerticalAlignment.Center,Padding=new Thickness(8,0,8,0),CornerRadius=new CornerRadius(5),Background=ColorOf("#66000000"),Child=num};
   Canvas.SetLeft(monitor,(m.Area.Left-left)*scale);Canvas.SetTop(monitor,(m.Area.Top-top)*scale);
   monitor.MouseLeftButtonUp+=(o,e)=>{selected=m.Id;Render();};canvas.Children.Add(monitor);
  }
  Add(canvas);Section("壁纸分配");
  foreach(var m in screens){
   var pick=Pick(cfg.Albums.Select(a=>a.Name).ToArray(),cfg.Albums.IndexOf(AlbumFor(m.Id)),i=>{selected=m.Id;Assign(m.Id,cfg.Albums[i]);},190);
   pick.IsEnabled=cfg.Independent||m==screens[0];
   Add(Card(Split(Text(m.Label),pick,Btn("时间计划  ›",()=>{selected=m.Id;Go(1);})),selected==m.Id));
  }
  Add(Card(Split(Stack(Text("记住显示器设置",15,true),Text("重新连接时自动恢复壁纸和时间计划",13,false,sub)),Btn(cfg.Remember?"已开启":"已关闭",()=>{cfg.Remember=!cfg.Remember;Commit();},cfg.Remember))));
 }
 static string Size(string dir)=>((Directory.Exists(dir)?Directory.GetFiles(dir).Sum(x=>new FileInfo(x).Length):0)/1048576.0).ToString("0.0")+" MB";
 void Settings(){
  Head("设置");Section("启动与后台");
  Add(Card(Split(Text("登录时自动启动 Skyfade"),Btn(Native.Startup?"已开启":"已关闭",()=>{Native.Startup=!Native.Startup;Render();},Native.Startup))));
  Add(Card(Text("关闭窗口后仅保留系统托盘和定时切换。右键托盘图标可完全退出。",14,false,sub)));
  Section("外观");Add(Card(Split(Text("应用主题"),Pick(new[]{"跟随系统","浅色","深色"},cfg.Theme,i=>{cfg.Theme=i;Store.Save(cfg);Render();}))));
  Section("存储");
  Add(Card(Split(Text("本地壁纸     "+cfg.Albums.Count+" 个合集 · "+Size(Store.Images)),Btn("打开文件夹",()=>Process.Start("explorer.exe","\""+Store.Images+"\"")))));
  Add(Card(Split(Text("缩略图缓存     "+Size(Cache)),Btn("清理缓存",()=>{
   if(Directory.Exists(Cache))foreach(string file in Directory.GetFiles(Cache,"*.jpg"))if(System.Text.RegularExpressions.Regex.IsMatch(Path.GetFileName(file),@"^[a-f0-9]{64}\.(jpg|bmp|png)\.jpg$"))File.Delete(file);
   Render();
  }))));
  Add(Card(Split(Text("双击 .skyfade 文件导入合集"),Btn("注册文件关联",()=>{Native.Associate();Warn("已登记当前程序路径。移动程序后请重新注册。");}))));
  Section("关于");
  Add(Card(Split(Stack(Text("Skyfade   "+Version,16,true),Text("Windows x64   ·   测试版",13,false,sub)),Btn("检查更新",()=>Process.Start("https://github.com/kcdchairs/Skyfade/releases")))));
 }
}
