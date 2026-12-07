; 博主圆桌（Creator Roundtable）Windows 安装器（Inno Setup 6）。
;
; 用法（在 Windows 上，已装 Inno Setup 6）：
;   iscc /DMyAppVersion=1.0.0 installer.iss
;   产出：Output\CreatorRoundtable_1.0.0_windows_x64.exe
;
; 默认仅在目标机器未安装 WebView2 Runtime 时，通过微软官方引导程序按需在线安装（安装包体积显著减小）。
; 如需离线捆绑，可额外传入：/DMyWebView2Installer=<MicrosoftEdgeWebView2RuntimeInstallerX64.exe 路径>
;
; 默认从 ..\..\build\windows\x64\runner\Release 取 flutter build windows --release 的产物。
; 可用 /DMySourceDir=<目录> 覆盖产物路径。

#ifndef MySourceDir
  #define MySourceDir AddBackslash(ExtractFileDir(ExtractFileDir(RemoveBackslash(SourcePath)))) + "build\windows\x64\runner\Release"
#endif

#define MyAppName "博主圆桌"
#define MyAppPublisher "cn.qkfintech.zhiban.roundtable"
#define MyAppExeName "CreatorRoundtable.exe"
#define MyAppExeFull MySourceDir + "\" + MyAppExeName

#if !FileExists(MyAppExeFull)
  #error 找不到 CreatorRoundtable.exe，请先运行 flutter build windows --release
#endif

#if !FileExists(MySourceDir + "\msvcp140.dll") || !FileExists(MySourceDir + "\vcruntime140.dll") || !FileExists(MySourceDir + "\vcruntime140_1.dll")
  #error 缺少 Release VC++ 运行库，请重新运行 flutter build windows --release；运行库必须随应用分发
#endif

#if !FileExists(MySourceDir + "\data\flutter_assets\assets\file_preview\viewer.html") || !FileExists(MySourceDir + "\WebView2Loader.dll")
  #error 缺少文件预览组件，请重新运行 flutter build windows --release
#endif

#ifdef MyWebView2Installer
  #if !FileExists(MyWebView2Installer)
    #error 找不到指定的 WebView2 离线安装器：{#MyWebView2Installer}
  #endif
#endif

#define MyAppFileVersion GetVersionNumbersString(MyAppExeFull)
#ifndef MyAppVersion
  #define MyAppVersion MyAppFileVersion
#endif

[Setup]
; 博主圆桌独立版专用稳定 AppId，不与知办AI商业版或社区版共用。
AppId={{E4A7D291-6C38-4F1B-9A5E-8B204D7C1F63}
AppName={#MyAppName}
AppVersion={#MyAppVersion}
AppPublisher={#MyAppPublisher}
DefaultDirName={autopf}\{#MyAppName}
PrivilegesRequired=admin
DefaultGroupName={#MyAppName}
DisableProgramGroupPage=yes
OutputDir=Output
OutputBaseFilename=CreatorRoundtable_{#MyAppVersion}_windows_x64
SetupIconFile=..\runner\resources\app_icon.ico
UninstallDisplayIcon={app}\{#MyAppExeName}
Compression=lzma2
SolidCompression=yes
WizardStyle=modern
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
MinVersion=10.0
; 升级时关闭/重启正在运行的应用，避免文件占用导致更新失败。
CloseApplications=yes
RestartApplications=yes
SetupLogging=yes
; 把版本号写进生成的 setup.exe 文件属性（资源管理器 → 属性 → 详细信息 → 文件版本）。
; VersionInfoVersion 需为数字版本（如 1.0.0.2）；由 CreatorRoundtable.exe 的 GetVersionNumbersString 提供。
VersionInfoVersion={#MyAppFileVersion}
VersionInfoProductVersion={#MyAppVersion}
VersionInfoProductName={#MyAppName}
VersionInfoCompany={#MyAppPublisher}
VersionInfoDescription={#MyAppName} Setup
; 未做 Authenticode 代码签名：安装/更新首启会触发 SmartScreen「未知发布者」提示。

[Languages]
Name: "chinesesimplified"; MessagesFile: "compiler:Languages\ChineseSimplified.isl"
Name: "english"; MessagesFile: "compiler:Default.isl"

[Tasks]
Name: "desktopicon"; Description: "{cm:CreateDesktopIcon}"; GroupDescription: "{cm:AdditionalIcons}"; Flags: unchecked

[Files]
Source: "{#MySourceDir}\*"; DestDir: "{app}"; Flags: ignoreversion recursesubdirs createallsubdirs
#ifdef MyWebView2Installer
Source: "{#MyWebView2Installer}"; DestDir: "{tmp}"; DestName: "MicrosoftEdgeWebView2RuntimeInstallerX64.exe"; Flags: dontcopy
#endif

[Icons]
Name: "{group}\{#MyAppName}"; Filename: "{app}\{#MyAppExeName}"
Name: "{autodesktop}\{#MyAppName}"; Filename: "{app}\{#MyAppExeName}"; Tasks: desktopicon

[Run]
Filename: "{app}\{#MyAppExeName}"; Description: "{cm:LaunchProgram,{#MyAppName}}"; Flags: nowait postinstall skipifsilent

[Code]
function HasWebView2: Boolean;
var
  Version: String;
  ClientKey: String;
begin
  ClientKey := 'SOFTWARE\Microsoft\EdgeUpdate\Clients\{F3017226-FE2A-4295-8BDF-00C3A9A7E4C5}';
  { This is a machine-wide installer. HKCU could belong to the administrator
    who approved elevation, rather than the user who will run the app. }
  Result := RegQueryStringValue(HKLM32, ClientKey, 'pv', Version) and
    (Version <> '') and (Version <> '0.0.0.0');
end;

function PrepareToInstall(var NeedsRestart: Boolean): String;
var
  ExitCode: Integer;
  InstallerPath: String;
begin
  Result := '';
  if HasWebView2 then Exit;

#ifdef MyWebView2Installer
  ExtractTemporaryFile('MicrosoftEdgeWebView2RuntimeInstallerX64.exe');
  InstallerPath := ExpandConstant('{tmp}\MicrosoftEdgeWebView2RuntimeInstallerX64.exe');
#else
  try
    DownloadTemporaryFile('https://go.microsoft.com/fwlink/p/?LinkId=2124703',
      'MicrosoftEdgeWebView2Setup.exe', '', nil);
  except
    Result := '当前系统未安装 Microsoft Edge WebView2 Runtime，且下载官方安装程序失败，请检查网络后重试。';
    Exit;
  end;
  InstallerPath := ExpandConstant('{tmp}\MicrosoftEdgeWebView2Setup.exe');
#endif

  if not Exec(InstallerPath, '/silent /install', '', SW_HIDE, ewWaitUntilTerminated, ExitCode) then
    Result := '无法启动 Microsoft Edge WebView2 安装程序，请重试。'
  else if (ExitCode <> 0) and (ExitCode <> 3010) then
    Result := 'Microsoft Edge WebView2 安装失败（' + IntToStr(ExitCode) + '），请重试。'
  else begin
    NeedsRestart := ExitCode = 3010;
    if not HasWebView2 then
      Result := '未检测到 Microsoft Edge WebView2 Runtime，安装已中止，请重试。';
  end;
end;
