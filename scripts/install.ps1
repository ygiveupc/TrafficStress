# 安装到已连接的鸿蒙设备并启动
#
# 用法：
#   .\scripts\install.ps1                # 安装并启动
#   .\scripts\install.ps1 -NoStart       # 只安装不启动
#   .\scripts\install.ps1 -Log           # 安装、启动并跟踪日志
#
# 前置条件：手机已开启 USB 调试、hdc 已授权（hdc list targets 能看到设备状态为 Connected）

param(
  [string]$DevEcoHome = "C:\Program Files\Huawei\DevEco Studio",
  [string]$BundleName = "com.example.trafficstress",
  [string]$AbilityName = "EntryAbility",
  [switch]$NoStart,
  [switch]$Log
)

$ErrorActionPreference = "Stop"
$proj = Split-Path -Parent $PSScriptRoot
if (-not (Test-Path (Join-Path $proj "build-profile.json5"))) {
  $proj = $PSScriptRoot
}

$hdc = "$DevEcoHome\sdk\default\openharmony\toolchains\hdc.exe"
if (-not (Test-Path $hdc)) {
  Write-Error "找不到 hdc：$hdc"
}

Write-Host "==> 已连接设备："
& $hdc list targets
$targets = & $hdc list targets
if ($targets -notmatch "\d") {
  Write-Error "没有检测到设备，请检查 USB 调试与授权状态"
}

$hap = Get-ChildItem (Join-Path $proj "entry\build\default\outputs\default") -Filter "*-signed.hap" -ErrorAction SilentlyContinue |
  Sort-Object LastWriteTime -Descending | Select-Object -First 1
if ($null -eq $hap) {
  Write-Error "未找到已签名的 HAP，请先运行 .\scripts\build.ps1"
}

Write-Host "==> 安装：$($hap.Name)"
& $hdc install -r $hap.FullName

if (-not $NoStart) {
  Write-Host "==> 启动应用"
  & $hdc shell aa force-stop $BundleName | Out-Null
  & $hdc shell aa start -a $AbilityName -b $BundleName
  Start-Sleep -Seconds 3
  Write-Host "==> 进程状态："
  & $hdc shell "ps -ef | grep $BundleName | grep -v grep"
}

if ($Log) {
  Write-Host "==> 跟踪日志（Ctrl+C 退出）"
  & $hdc shell hilog -x | Select-String "\[stress\]|trafficstress"
}
