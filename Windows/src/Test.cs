using System;
using System.Linq;
using System.IO;
using System.IO.Compression;
class Test{
 static void Reject(Action action){
  try{action();}catch(InvalidDataException){return;}
  throw new Exception("invalid input accepted");
 }
 static void Check(bool b){if(!b)throw new Exception("check failed");}
 static void Main(){
 var a=new Album(); foreach(var t in new[]{330,600,1080,1170})a.Items.Add(new Frame{Minute=t});
 var times=a.Times(360,1110);
 Check(Album.Index(times,0)==3&&Album.Index(times,330)==0&&Album.Index(times,1169)==2);
 a.Items[0].Rule=1;a.Items[0].Minute=30;a.Items[3].Rule=4;a.Items[3].Minute=60;
 Check(times.SequenceEqual(a.Times(360,1110)));
 for(int k=0;k<4;k++)a.Items[k].File=k.ToString();
 a.MovePicture(0,2);Check(a.Items[2].File=="0"&&a.Times(360,1110).SequenceEqual(times));
 var sun=Sun.At(new DateTime(2026,6,21),39.9,116.4,480);
 Check(Math.Abs(sun[0]-286)<6&&Math.Abs(sun[1]-1186)<6);
 var r=new Random(3);
 for(int n=0;n<10000;n++){
 int rise=r.Next(1440),set=r.Next(1440);
 var cycle=a.Times(rise,set);
 Check(cycle.All(t=>t>=0&&t<1440)&&cycle.Distinct().Count()==4);
 Check(Enumerable.Range(0,4).Count(i=>cycle[i]>cycle[(i+1)%4])==1);
 var s=a.Times(Math.Max(30,rise),Math.Min(1379,set));
 Check(s[0]>=0&&s[3]<1440&&s[0]<s[1]&&s[1]<s[2]&&s[2]<s[3]);
 }
 Check(a.Items[0].Minute==30);
 var late=new Album{Items={new Frame{Minute=1439},new Frame{Minute=1439}}};
 Check(late.Times(360,1080).SequenceEqual(new[]{1438,1439}));
 var night=new Album{Items={new Frame{Minute=360},new Frame{Rule=4,Minute=120}}};
 Check(night.Times(360,1390).SequenceEqual(new[]{360,70}));
 var day=new DayPlan(night,i=>new[]{360,i<0?1390:1380});
 Check(day.Current(69).Index==0&&day.Current(70).Index==1&&day.Next(1439).Minute==1500);
 var dawn=new Album{Items={new Frame{Rule=1,Minute=120},new Frame{Minute=720}}};
 var early=new DayPlan(dawn,i=>new[]{i>0?60:90,1080});
 Check(early.Today[0]==1380&&early.Current(1379).Index==1&&early.Current(1380).Index==0);
 Console.WriteLine("OK: previous sunset and next sunrise across midnight");
 Console.WriteLine("OK: midnight, solar offsets, Beijing solstice, 10000 conflicts");
 Check(Sun.At(new DateTime(2026,6,21),89,0,0)==null);
 Store.Root=Path.Combine(Path.GetTempPath(),"skyfade-"+Guid.NewGuid().ToString("N"));
 try{
  var state=Store.Load();
  var bytes=File.ReadAllBytes("icon.png");
  string key=Store.Add(new MemoryStream(bytes),".png");
  foreach(var f in a.Items)f.File=Store.Add(new MemoryStream(bytes),".PNG");
  Check(Directory.GetFiles(Store.Images).Length==1);
  state.Albums.Add(a);state.Active=a.Id;Store.Save(state);state.City="深圳";Store.Save(state);
  Check(Store.Load().City=="深圳"&&Store.Load().Albums[0].Id==a.Id);
  var pack=Path.Combine(Store.Root,"昼夜.skyfade");
  Store.Export(a,pack); File.Delete(Store.PathOf(key));
  var copy=Store.Import(pack);
  Check(copy.Id!=a.Id&&copy.Items.Count==4&&copy.Times(360,1110).SequenceEqual(times)&&File.ReadAllBytes(Store.PathOf(key)).SequenceEqual(bytes));
  using(var s=File.Open(pack,FileMode.Open,FileAccess.ReadWrite))
  using(var z=new ZipArchive(s,ZipArchiveMode.Update)){
   z.GetEntry(key).Delete();using(var w=z.CreateEntry(key).Open())w.WriteByte(123);
  }
  Reject(()=>Store.Import(pack));
  Check(File.ReadAllBytes(Store.PathOf(key)).SequenceEqual(bytes));
  copy.Items[0].File="../x.png";Reject(copy.Validate);
  copy.Items[0].File=key;copy.Items[0].Minute=1440;Reject(copy.Validate);
  try{Store.Write(Path.Combine(Store.Root,"state.xml"),f=>throw new IOException());}catch(IOException){}
  Check(Store.Load().City=="深圳");
  var big=new State();
  for(int i=0;i<180;i++)big.Albums.Add(new Album{Items=Enumerable.Repeat(a.Items[0],144).ToList()});
  Store.Save(big);
  Check(File.ReadAllText(Path.Combine(Store.Root,"state.xml")).Length>4000000);
  Check(Store.Load().Albums.Sum(x=>x.Items.Count)==25920);
  var second=Store.Add(new MemoryStream(bytes),".bmp");
  var pair=new Album{Items={new Frame{File=second},new Frame{File=key}}};
  Store.Export(pair,pack);File.Delete(Store.PathOf(second));
  Reject(()=>Store.Import(pack,x=>throw new InvalidDataException("simulated commit failure")));
  Check(!File.Exists(Store.PathOf(second))&&File.Exists(Store.PathOf(key)));
  using(var z=new ZipArchive(File.Open(pack,FileMode.Open),ZipArchiveMode.Update))z.GetEntry(key).Delete();
  Reject(()=>Store.Import(pack));
  Check(!File.Exists(Store.PathOf(second))&&File.Exists(Store.PathOf(key)));
  Console.WriteLine("OK: 25,920 entries reload, partial import rollback, failed save cleanup");
  Console.WriteLine("OK: state, atomic rollback, duplicate, ZIP round trip, digest, traversal, invalid times, polar day");
 }finally{Directory.Delete(Store.Root,true);}
 }}
