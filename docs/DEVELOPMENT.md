# 开发指南

## 环境要求

| 项 | 版本 | 说明 |
| --- | --- | --- |
| DevEco Studio | 26.0.0.865 或更新 | 自带 SDK / hvigor / node / JBR |
| HarmonyOS SDK | API 12 起 | 实测环境为 API 26 |
| 目标设备 | HarmonyOS 5.0+ | 实测 HarmonyOS 7.0.0.109（API 26） |

工程无需任何三方依赖，`oh-package.json5` 的 `dependencies` 为空，无需联网同步。

## 首次配置

1. DevEco Studio → `File → Open` 打开工程根目录（含 `build-profile.json5` 那一层）
2. 登录华为账号（个人开发者免费，需实名认证）
3. `File → Project Structure → Project → Signing Configs` → 勾选 **Automatically generate signature**
4. 手机连电脑、开启 USB 调试、弹窗点「始终允许」

自动签名会把证书、Profile、密钥库写到 `~/.ohos/config/`，并在 `build-profile.json5`
的 `signingConfigs` 段填入路径与密码。

> ⚠️ `signingConfigs` 里的密码是明文。若要开源或把工程分享给别人，先删掉整段
> `signingConfigs`，让对方用自己的账号重新生成。

## 构建与安装

命令行方式（不想开 IDE 时）：

```powershell
# 构建（debug）
.\scripts\build.ps1

# 构建 release
.\scripts\build.ps1 -Mode release

# 安装并启动
.\scripts\install.ps1

# 安装、启动并跟踪日志
.\scripts\install.ps1 -Log
```

手动执行的关键点：**`JAVA_HOME` 必须指向 DevEco 自带的 JBR**。
指向系统 Java 8 会导致签名报 `Init keystore failed / parseAlgParameters failed`。

```powershell
$R = 'C:\Program Files\Huawei\DevEco Studio'
$env:JAVA_HOME = "$R\jbr"
$env:DEVECO_SDK_HOME = "$R\sdk"
$env:NODE_HOME = "$R\tools\node"
$env:Path = "$R\jbr\bin;$R\tools\node;$R\sdk\default\openharmony\toolchains;$R\tools\ohpm\bin;$R\tools\hvigor\bin;$env:Path"
& "$R\tools\hvigor\bin\hvigorw.bat" assembleHap --mode module -p product=default -p buildMode=debug --no-daemon
```

产物：`entry\build\default\outputs\default\entry-default-signed.hap`

## 调试常用命令

```powershell
$hdc = 'C:\Program Files\Huawei\DevEco Studio\sdk\default\openharmony\toolchains\hdc.exe'

# 设备列表（Connected / Unauthorized）
& $hdc list targets

# 安装 / 卸载
& $hdc install -r path\to\entry-default-signed.hap
& $hdc uninstall com.example.trafficstress

# 启动 / 停止
& $hdc shell aa start -a EntryAbility -b com.example.trafficstress
& $hdc shell aa force-stop com.example.trafficstress

# 查看进程
& $hdc shell "ps -ef | grep trafficstress | grep -v grep"

# 应用日志（代码里打了 [stress] 前缀）
& $hdc shell "hilog -x | grep '\[stress\]'"

# 截图
& $hdc shell "snapshot_display -f /data/local/tmp/shot.jpeg"
& $hdc file recv /data/local/tmp/shot.jpeg .\shot.jpeg

# 导出当前界面布局（含控件坐标与文本，适合排查 UI）
& $hdc shell "uitest dumpLayout -p /data/local/tmp/layout.json"
& $hdc file recv /data/local/tmp/layout.json .\layout.json

# 模拟点击 / 滑动（坐标需用上面的 dumpLayout 确认）
& $hdc shell uitest uiInput click 630 2512
& $hdc shell uitest uiInput swipe 630 1900 630 600 600

# 检查网络接口（确认当前走 Wi-Fi 还是移动数据）
& $hdc shell "ifconfig | grep -E '^[a-z]|inet addr'"
```

## 常见问题

| 现象 | 原因 | 处理 |
| --- | --- | --- |
| `error: no signature file. code:9568320` | HAP 未签名 | 在 Project Structure 里开启自动签名后重新构建 |
| `Init keystore failed` / `parseAlgParameters failed` | 用了系统 Java 8 签名 | 让 `JAVA_HOME` 指向 `DevEco Studio\jbr` |
| `hdc list targets` 显示 `Unauthorized` | 手机未授权 USB 调试 | 解锁手机点弹窗「始终允许」，或开发者选项里撤销授权后重插 |
| 设备列表为空 | 数据线只能充电 / 走扩展坞 | 换数据线直插主板 USB 口，USB 连接方式选「传输文件」 |
| 应用装好但闪退 | 系统版本低于 `compatibleSdkVersion` | 升级手机系统，或降低 `build-profile.json5` 里的兼容版本 |
| 压测速度只有几 KB | 源返回了反爬验证页 | 已内置预检与识别，会提示换源；换 CERNET / 多源混合 |
| 只有第一个请求成功、后面对话框卡住 | 额度太小瞬间跑满 | 调大额度，或用定时压测 |

## 代码规范

- 全部 ArkTS，**不用 `any`**，不用 `@ts-ignore`
- UI 状态一律 `@State` 直接绑定，**不要用 `@Builder` 按值传参**（ArkUI 中不会触发刷新）
- 颜色只用 `model/Theme.ets` 里的常量
- 面向用户的文案用中文，代码注释写"为什么"而不是"做什么"
- 新增压测源必须确认：公开、允许测速、稳定可访问，并在 `README.md` 注明

## 提交规范

```
feat:     新功能
fix:      缺陷修复
perf:     性能优化
docs:     文档
refactor: 重构（不改行为）
chore:    构建 / 依赖 / 杂项
```

每次改动请同步更新 `CHANGELOG.md` 的 `[未发布]` 段落。
