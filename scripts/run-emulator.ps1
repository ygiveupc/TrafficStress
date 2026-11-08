# 启动 HarmonyOS 模拟器并部署应用
#
# 用法：
#   .\scripts\run-emulator.ps1                 # 启动模拟器 + 安装 + 启动应用
#   .\scripts\run-emulator.ps1 -NoStart        # 只启动模拟器，不部署
#   .\scripts\run-emulator.ps1 -Stop           # 关闭模拟器
#
# 前置条件：
#   1. 已下载模拟器系统镜像（Emulator.exe -install -deviceType phone -osVersion "HarmonyOS 7.0.0(26.0.0)"）
#   2. 已开启 Hyper-V（Microsoft-Hyper-V-All + HypervisorPlatform），否则模拟器起不来
#
# 镜像默认下载到 %LOCALAPPDATA%\Huawei\Sdk，与实例配置里的 sdkPath 不同，
# 所以启动时必须显式传 -imageRoot，否则模拟器找不到镜像直接卡住。

param(
  [string]$DevEcoHome = "C:\Program Files\Huawei\DevEco Studio",
  [string]$HvdName = "Mate 90 Pro",
  [string]$ImageRoot = "$env:LOCALAPPDATA\Huawei\Sdk",
  [int]$TimeoutSec = 300,
  [switch]$NoStart,
  [switch]$Stop
)

$ErrorActionPreference = "Stop"

$emulator = Join-Path $DevEcoHome "tools\emulator\Emulator.exe"
$hdc = Join-Path $DevEcoHome "sdk\default\openharmony\toolchains\hdc.exe"
foreach ($p in @($emulator, $hdc)) {
  if (-not (Test-Path $p)) { Write-Error "找不到：$p" }
}

if ($Stop) {
  Write-Host "==> 关闭模拟器 $HvdName"
  & $emulator -stop $HvdName
  exit 0
}

# 找模拟器设备（排除 COM 串口）
function Get-EmulatorTarget {
  $out = & $hdc list targets 2>$null
  # 无设备时 hdc 打印 [Empty]（带方括号），串口设备（COM1…）也不是模拟器，都要排除
  $out | Where-Object {
    $_ -match '\S' -and $_ -notmatch '^COM\d' -and $_ -notmatch 'Empty'
  } | Select-Object -First 1
}

$existing = Get-EmulatorTarget
if ($existing) {
  Write-Host "==> 模拟器已在运行：$existing"
} else {
  if (-not (Test-Path (Join-Path $ImageRoot "system-image\HarmonyOS-7.0.0\phone_all_x86\system.img"))) {
    Write-Error "镜像不存在：$ImageRoot\system-image\HarmonyOS-7.0.0\phone_all_x86\system.img`n请先执行：`n  & "$emulator" -install -deviceType phone -osVersion "HarmonyOS 7.0.0(26.0.0)""
  }

  # Hyper-V 未开启时模拟器会静默卡住，先做个前置判断
  $hv = Get-Service -Name vmcompute -ErrorAction SilentlyContinue
  if ($null -eq $hv) {
    Write-Warning "Hyper-V 似乎未启用（找不到 vmcompute 服务），模拟器可能无法启动。"
    Write-Warning "请以管理员身份运行 enable-hyperv.bat 并重启电脑。"
  }

  Write-Host "==> 启动模拟器 $HvdName（冷启动约 1-2 分钟）"
  # 模拟器进程常驻，用独立窗口跑，不阻塞脚本
  Start-Process -FilePath $emulator -ArgumentList @('-start', $HvdName, '-imageRoot', $ImageRoot) -WindowStyle Minimized

  Write-Host "==> 等待设备上线（最多 $TimeoutSec 秒）"
  $deadline = (Get-Date).AddSeconds($TimeoutSec)
  $target = $null
  while ((Get-Date) -lt $deadline) {
    Start-Sleep -Seconds 3
    $target = Get-EmulatorTarget
    if ($target) { break }
    Write-Host "    ..."
  }
  if (-not $target) {
    Write-Error "等待超时，模拟器未能上线。请检查：`n  1) Hyper-V 是否已开启并重启`n  2) 是否需要开启 BIOS 虚拟化（SVM）`n  3) 日志：$env:LOCALAPPDATA\Huawei\Emulator\deployed\$HvdName\Log\Emulator.log"
  }
  Write-Host "==> 设备已上线：$target"
}

if ($NoStart) { exit 0 }

Write-Host "==> 等待系统启动完成"
Start-Sleep -Seconds 5
& $hdc shell "param get bootevent.boot.completed" 2>$null | ForEach-Object { Write-Host "    $_" }

& (Join-Path $PSScriptRoot "install.ps1") -DevEcoHome $DevEcoHome
