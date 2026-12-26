# Skyfade Windows x64 • Beta 1

Windows 开发环境使用 Visual Studio 2022、.NET 桌面开发工作负载与 .NET Framework 4.8 Developer Pack。在本目录运行 dotnet build Skyfade.csproj -c Release。此项目文件供 Windows 开发使用，未在 Windows 执行。发行包使用 Roslyn 4.12.0 直接编译，命令见 build.sh。

Mac 交叉构建目录布局为 build.sh、icon.png、src/、sdk/、ref/ 和 microsoft.net.compilers.toolset/。sdk 为 .NET 8.0.15 运行时，ref 为 Microsoft.NETFramework.ReferenceAssemblies.net48 1.0.3 NuGet 包解压目录，编译器为 Microsoft.Net.Compilers.Toolset 4.12.0 NuGet 包解压目录。bash build.sh test 编译并运行跨平台核心测试，bash build.sh 生成 Skyfade.exe。将 src/Skyfade.exe.config 一同分发。

Core.cs 负责时间规则、配置和 ZIP/XML 合集。Native.cs 封装桌面 COM 与注册表。App.cs 管理托盘、定时唤醒和 --self-test。UI.cs 为运行时构建的 WPF 界面。自检使用临时目录，不改桌面。

测试版未签名。真实系统行为和后台内存需要另行验证。使用前阅读测试包内 README.txt。

运行 bash build.sh test 后可用 bash monitor-test.sh 回归测试显示器故障隔离和回滚。脚本抽取 App.cs、Native.cs 中的实际调度与应用方法，将设备枚举、桌面读写与托盘替换为内存模拟。该测试不覆盖 Windows COM 调用或 WPF 界面。
