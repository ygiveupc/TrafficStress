# 一键构建 HAP（含签名）
#
# 用法：
#   .\scripts\build.ps1              # debug 构建
#   .\scripts\build.ps1 -Mode release
#
# 前置条件：
#   1. 已安装 DevEco Studio（默认 C:\Program Files\Huawei\DevEco Studio）
#   2. 已在 IDE 中勾选「Automatically generate signature」，生成签名材料到 ~/.ohos/config
#
# 注意：JAVA_HOME 必须指向 DevEco 自带的 JBR。
# 如果指向系统里的 Java 8，签名工具会报 Init keystore failed / parseAlgParameters failed。

param(
  [string]$DevEcoHome = "C:\Program Files\Huawei\DevEco Studio",
  [string]$Mode = "debug"
)

$ErrorActionPreference = "Stop"
$proj = Split-Path -Parent $PSScriptRoot
if (-not (Test-Path (Join-Path $proj "build-profile.json5"))) {
  $proj = $PSScriptRoot
}

if (-not (Test-Path $DevEcoHome)) {
  Write-Error "找不到 DevEco Studio：$DevEcoHome（可用 -DevEcoHome 指定）"
}

# 构建环境：JBR + node + SDK + hvigor
$env:JAVA_HOME = "$DevEcoHome\jbr"
$env:DEVECO_HOME = $DevEcoHome
$env:DEVECO_SDK_HOME = "$DevEcoHome\sdk"
$env:NODE_HOME = "$DevEcoHome\tools\node"
$env:Path = "$DevEcoHome\jbr\bin;$DevEcoHome\tools\node;$DevEcoHome\sdk\default\openharmony\toolchains;$DevEcoHome\tools\ohpm\bin;$DevEcoHome\tools\hvigor\bin;$env:Path"

Write-Host "==> 工程目录：$proj"
Write-Host "==> 构建模式：$Mode"

Set-Location $proj
& "$DevEcoHome\tools\hvigor\bin\hvigorw.bat" assembleHap --mode module -p product=default -p buildMode=$Mode --no-daemon
if ($LASTEXITCODE -ne 0) {
  Write-Error "构建失败（退出码 $LASTEXITCODE）"
}

$out = Join-Path $proj "entry\build\default\outputs\default"
$hap = Get-ChildItem $out -Filter "*-signed.hap" -ErrorAction SilentlyContinue | Select-Object -First 1
if ($null -ne $hap) {
  $mb = [math]::Round($hap.Length / 1MB, 2)
  Write-Host ""
  Write-Host "==> 构建成功：$($hap.FullName)（$mb MB）" -ForegroundColor Green
  Write-Host "==> 安装到设备：.\scripts\install.ps1"
} else {
  Write-Warning "未找到 signed HAP，请检查签名配置（Project Structure → Signing Configs）"
  Get-ChildItem $out -Filter "*.hap" -ErrorAction SilentlyContinue | ForEach-Object { Write-Host "  产物：$($_.Name)" }
}
