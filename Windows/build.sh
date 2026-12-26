set -eu
cd "$(dirname "$0")"
csc(){ sdk/dotnet microsoft.net.compilers.toolset/tasks/netcore/bincore/csc.dll -nologo -noconfig -nostdlib -optimize+ -deterministic "$@"; }
if [ "${1:-}" = test ]; then
  for f in sdk/shared/Microsoft.NETCore.App/8.0.15/*.dll; do echo "-r:$f"; done > core.rsp
  csc @core.rsp src/Core.cs src/Test.cs -out:test.dll
  echo '{"runtimeOptions":{"tfm":"net8.0","framework":{"name":"Microsoft.NETCore.App","version":"8.0.15"}}}' > test.runtimeconfig.json
  sdk/dotnet test.dll
else
  for f in mscorlib System System.Core System.Xml System.IO.Compression System.Drawing System.Windows.Forms WindowsBase PresentationCore PresentationFramework System.Xaml System.Device System.Runtime.Serialization; do echo "-r:ref/build/.NETFramework/v4.8/$f.dll"; done > win.rsp
  csc @win.rsp -target:winexe -platform:x64 -win32icon:src/Skyfade.ico -win32manifest:src/app.manifest -out:Skyfade.exe src/{Core,Native,App,UI}.cs
fi
