using System;
using System.IO;
using System.Linq;
using System.Collections.Generic;
using System.IO.Compression;
using System.Security.Cryptography;
using System.Xml;
using System.Xml.Serialization;
using System.Text.RegularExpressions;

public class Frame {
 public string File;
 public int Rule,Minute;
 public Frame Copy()=> (Frame)MemberwiseClone();
}
public class Album {
 public int Version=1;
 public string Id=Guid.NewGuid().ToString("N"),Name="新建合集";
 public List<Frame> Items=new List<Frame>();
 // Minutes relative to the date of the solar event. Keep the day offset.
 internal int[] Anchored(int rise,int set){
  var raw=Items.Select(f=>{
   int t=f.Rule==0?f.Minute:(f.Rule<=2?rise:set)+(f.Rule%2==1?-1:1)*f.Minute;
   return t;
  }).ToArray();
  // A collision alone should not push a fixed 23:59 slot into tomorrow.
  int last=raw.Length==0?1439:Math.Max(1439,raw.Max());
  for(int i=0;i<raw.Length;i++){
   int lower=i==0?int.MinValue:raw[i-1]+1;
   raw[i]=Math.Min(last-(raw.Length-1-i),Math.Max(lower,raw[i]));
  }
  return raw;
 }
 public int[] Times(int rise,int set)=>new DayPlan(this,day=>new[]{rise,set}).Today;
 public void MovePicture(int from,int to){
  // Time slots stay in place when a user reorders the pictures.
  var names=Items.Select(f=>f.File).ToList();
  var moved=names[from];names.RemoveAt(from);names.Insert(to,moved);
  for(int i=0;i<Items.Count;i++)Items[i].File=names[i];
 }
 public static int Index(int[] times,int minute){
  return Enumerable.Range(0,times.Length).OrderBy(i=>times[i]<=minute?times[i]:times[i]-1440).Last();
 }
 public void Validate(){
  if(Version!=1||string.IsNullOrWhiteSpace(Name)||Name.Length>80||Items==null||Items.Count<1||Items.Count>144||
    Items.Any(f=>f==null||f.Rule<0||f.Rule>4||f.Minute<0||f.Minute>=1440||!Regex.IsMatch(f.File??"",@"\A[a-f0-9]{64}\.(jpg|png|bmp)\z")))
   throw new InvalidDataException("合集格式或时间规则无效");
 }
}
// Generate adjacent dates so a late sunset and an early sunrise can cross midnight.
// All consumers use the same chronological events, even if a rule skips a calendar date.
public sealed class DayPlan {
 public struct Event { public int Minute,Index; }
 public readonly List<Event> Events=new List<Event>();
 public readonly int[] Today;
 public DayPlan(Album album,Func<int,int[]> solar){
  int n=album.Items.Count;
  Today=Enumerable.Repeat(-1,n).ToArray();
  if(n==0)return;
  var raw=new List<Event>();
  for(int day=-3;day<=3;day++){
   int[] sun=solar(day)??new[]{360,1080};
   int[] times=album.Anchored(sun[0],sun[1]);
   for(int j=0;j<n;j++)raw.Add(new Event{Minute=day*1440+times[j],Index=j});
  }
  // Resolve conflicts across the boundary between successive daily cycles.
  for(int k=raw.Count-2;k>=0;k--){
   var e=raw[k];e.Minute=Math.Min(e.Minute,raw[k+1].Minute-1);raw[k]=e;
  }
  foreach(var e in raw){
   if(e.Minute>=0&&e.Minute<1440)Today[e.Index]=e.Minute;
   Events.Add(e);
  }
 }
 public Event Current(int minute)=>Events.Last(e=>e.Minute<=minute);
 public Event Next(int minute)=>Events.First(e=>e.Minute>minute);
}
public static class Sun {
 // NOAA fractional-year approximation. Null indicates no sunrise/sunset.
 public static int[] At(DateTime d,double lat,double lon,double offset){
  double k=Math.PI/180,g=2*Math.PI*(d.DayOfYear-1)/(DateTime.IsLeapYear(d.Year)?366:365);
  double e=229.18*(.000075+.001868*Math.Cos(g)-.032077*Math.Sin(g)-.014615*Math.Cos(2*g)-.040849*Math.Sin(2*g));
  double dec=.006918-.399912*Math.Cos(g)+.070257*Math.Sin(g)-.006758*Math.Cos(2*g)+.000907*Math.Sin(2*g)-.002697*Math.Cos(3*g)+.00148*Math.Sin(3*g);
  double x=Math.Cos(90.833*k)/(Math.Cos(lat*k)*Math.Cos(dec))-Math.Tan(lat*k)*Math.Tan(dec);
  if(Math.Abs(x)>1||double.IsNaN(x))return null;
  double noon=720-4*lon-e+offset, half=4*Math.Acos(x)/k;
  return new[]{(int)Math.Round(noon-half),(int)Math.Round(noon+half)};
 }
}
public class BindingInfo {public string Device,AlbumId;}
public class State {
 public List<Album> Albums=new List<Album>();
 public List<BindingInfo> Screens=new List<BindingInfo>();
 public string Active,City="北京";
 public double Lat=39.9042,Lon=116.4074;
 public bool Independent,Remember=true,Paused=true,Asked;
 public int Theme;
}
public static class Store {
 public static string Root=Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData),"Skyfade");
 public static string Images=>Path.Combine(Root,"Images");
 public static string PathOf(string file)=>Path.Combine(Images,file);
 public static Action<string> Verify;
 const long StateLimit=64L*1024*1024;
 static T Read<T>(Stream s,long limit=4000000){
  using(var xml=XmlReader.Create(s,new XmlReaderSettings{DtdProcessing=DtdProcessing.Prohibit,XmlResolver=null,MaxCharactersInDocument=limit}))
   return (T)new XmlSerializer(typeof(T)).Deserialize(xml);
 }
 public static State Load(){
  Directory.CreateDirectory(Images);
  string file=Path.Combine(Root,"state.xml");
  if(!File.Exists(file))return new State();
  using(var s=File.OpenRead(file)){var state=Read<State>(s,StateLimit);foreach(var a in state.Albums)a.Validate();return state;}
 }
 public static void Write(string file,Action<Stream> write){
  string tmp=file+"."+Guid.NewGuid().ToString("N")+".tmp";
  try{
   using(var f=File.Open(tmp,FileMode.CreateNew,FileAccess.Write)){write(f);f.Flush(true);}
   if(File.Exists(file))File.Replace(tmp,file,null);else File.Move(tmp,file);
  }finally{if(File.Exists(tmp))File.Delete(tmp);}
 }
 public static void Save(State s)=>Write(Path.Combine(Root,"state.xml"),f=>{
  new XmlSerializer(typeof(State)).Serialize(f,s);
  if(f.Length>StateLimit)throw new InvalidDataException("配置容量已满，原配置已保留。请先导出并精简合集。");
 });
 public static string Add(Stream stream,string ext,string expected=null,List<string> created=null){
  ext=ext.ToLowerInvariant();if(ext==".jpeg")ext=".jpg";
  if(ext!=".jpg"&&ext!=".png"&&ext!=".bmp")throw new InvalidDataException("仅支持 JPG、PNG、BMP");
  string tmp=PathOf(Guid.NewGuid().ToString("N")+ext);
  try{
   string file;
   using(var f=File.Open(tmp,FileMode.CreateNew,FileAccess.ReadWrite)){
    var buf=new byte[81920];int n;
    while((n=stream.Read(buf,0,buf.Length))>0){
     if(f.Length+n>64L*1024*1024)throw new InvalidDataException("单张图片超过 64 MB");
     f.Write(buf,0,n);
    }
    f.Position=0;
    using(var sha=SHA256.Create())file=BitConverter.ToString(sha.ComputeHash(f)).Replace("-","").ToLowerInvariant()+ext;
   }
   if(expected!=null&&file!=expected)throw new InvalidDataException("原图校验不通过");
   Verify?.Invoke(tmp);
   if(!File.Exists(PathOf(file))){File.Move(tmp,PathOf(file));created?.Add(PathOf(file));}
   else {
    bool valid;
    using(var existing=File.OpenRead(PathOf(file)))using(var h=SHA256.Create())
     valid=file==BitConverter.ToString(h.ComputeHash(existing)).Replace("-","").ToLowerInvariant()+ext;
    if(!valid)File.Replace(tmp,PathOf(file),null);
   }
   return file;
  }finally{if(File.Exists(tmp))File.Delete(tmp);}
 }
 public static void Export(Album a,string file){
  a.Validate();
  if(a.Items.Select(i=>i.File).Distinct().Sum(f=>new FileInfo(PathOf(f)).Length)>1023L*1024*1024)throw new InvalidDataException("合集过大，请拆分后再导出");
  Write(file,s=>{
   using(var z=new ZipArchive(s,ZipArchiveMode.Create,true)){
    using(var m=z.CreateEntry("album.xml").Open())new XmlSerializer(typeof(Album)).Serialize(m,a);
    foreach(var f in a.Items.Select(i=>i.File).Distinct())
     using(var input=File.OpenRead(PathOf(f)))using(var o=z.CreateEntry(f,CompressionLevel.NoCompression).Open())input.CopyTo(o);
   }
  });
 }
 public static Album Import(string file,Action<Album> commit=null){
  var created=new List<string>();
  try{
   var album=ReadArchive(file,created);
   commit?.Invoke(album);
   return album;
  }catch{
   foreach(var path in created)File.Delete(path);
   throw;
  }
 }
 static Album ReadArchive(string file,List<string> created){
  using(var stream=File.OpenRead(file)){
   if(stream.Length>1024L*1024*1024)throw new InvalidDataException("合集超过 1 GB");
   using(var z=new ZipArchive(stream,ZipArchiveMode.Read)){
    var m=z.GetEntry("album.xml");
    if(z.Entries.Count>145||m==null||m.Length>200000)throw new InvalidDataException("无效合集");
    Album a;using(var s=m.Open())a=Read<Album>(s);
    a.Validate();a.Id=Guid.NewGuid().ToString("N");
    long total=0;
    foreach(var f in a.Items.Select(i=>i.File).Distinct()){
     var entry=z.GetEntry(f);
     if(entry==null||(total+=entry.Length)>1024L*1024*1024)throw new InvalidDataException("缺少图片或合集过大");
     using(var s=entry.Open())Add(s,Path.GetExtension(f),f,created);
    }
    return a;
   }
  }
 }
}
