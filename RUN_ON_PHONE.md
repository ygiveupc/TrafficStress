# 把「流量压测」装到手机上 —— 完整操作手册

> 本项目是 **HAP（HarmonyOS 原生包）**，不是 APK。
> **只能装在运行 HarmonyOS NEXT（鸿蒙 5.0 及以上，含鸿蒙 6 / 7）的手机上**，
> HarmonyOS 4.x 及更早系统、安卓手机一律装不了。

---

## 第 0 步：先确认手机系统（最关键，别跳过）
手机 → **设置 → 关于手机**，看「HarmonyOS 版本」：

| 看到的版本 | 结论 |
| --- | --- |
| HarmonyOS 5.x / 6.x / 7.x（NEXT） | ✅ 可以装，继续往下 |
| HarmonyOS 4.x / 3.x / 2.x | ❌ 装不了，本工程不提供 APK |
| EMUI / 安卓 | ❌ 装不了 |

同时记下**手机型号**，后面排查问题要用。

---

## 第 1 步：安装 DevEco Studio（电脑端）

1. 打开官网下载页：`https://developer.huawei.com/consumer/cn/deveco-studio/`
2. 下载 **Windows 版 DevEco Studio**（选最新稳定版；手机是鸿蒙 6/7 就装对应最新版，5.x 装 5.0.0 Release 也能用）
3. 安装时**勾选安装 HarmonyOS SDK**（默认会勾，别取消）
4. 首次启动需要**登录华为账号**（个人开发者注册免费，需实名认证才能生成签名）
5. 装完后先别急着开工程，确认安装目录下有 `sdk` 文件夹

> 安装包约 2~3 GB，SDK 首次下载还要几个 GB，建议挂稳定网络。

---

## 第 2 步：手机开启开发者模式 + USB 调试

1. 设置 → 关于手机 → 连续点击「**软件版本**」7 次 → 输入锁屏密码 → 提示「已进入开发者模式」
2. 设置 → 系统 → **开发者选项** → 打开：
   - 「**USB 调试**」
   - 「仅充电模式下允许 ADB 调试」（如有此项，也打开）
3. 用**数据线**（能传数据的线，不是纯充电线）连接电脑
4. 手机弹出「是否允许 USB 调试」→ 勾选「**始终允许**」→ 确定
   （没弹窗就拔插一次，或在开发者选项里点「撤销 USB 调试授权」后重连）

---

## 第 3 步：打开工程并配置签名

1. DevEco Studio → **File → Open** → 选择本目录 `TrafficStress`（**选到含 `build-profile.json5` 的这一层，不要选 `entry`**）
2. 右下角等待 **hvigor sync / ohpm install** 完成（首次 1~5 分钟）
   - 若提示 `modelVersion` 升级，点确认即可
3. 右上角头像 → 登录华为账号
4. **File → Project Structure → Project → Signing Configs**
   → 勾选「**Automatically generate signature**」（自动生成签名）
   → 等待几十秒 → Apply → OK
   > 这一步会自动创建调试证书和 Profile，并写入 `build-profile.json5`。
   > 调试签名只对**已登记的调试设备**有效，换手机要重新配置。

---

## 第 4 步：运行到手机

1. 顶部设备下拉框应该出现你的手机型号；没有的话看第 6 步排查
2. 点绿色 ▶ **Run 'entry'**（或 Shift+F10）
3. 首次会编译 + 安装，手机上出现「**流量压测**」图标即成功
4. 建议首次试跑：**100MB + 4 并发 + Wi-Fi**，点「开始压测」，确认弹窗后观察实时网速是否跳动

---

## 第 5 步（可选）：打成 HAP 手动安装 / 私有分发

```bash
# 1. Build → Build Hap(s) / APP(s) → Build Hap(s)
# 2. 产物路径：
#    entry/build/default/outputs/default/entry-default-signed.hap
# 3. 手机连电脑后安装（hdc 在 DevEco 安装目录的 sdk/.../toolchains 下）：
hdc list targets                  # 确认设备已连接
hdc install -r entry-default-signed.hap
```

> ⚠️ HarmonyOS NEXT 没有「允许安装未知来源应用」开关。
> 给**别人**的手机装，必须把对方设备 UDID 加到 AGC 的调试 Profile 里重新签名，
> 或者申请**发布证书 + 发布 Profile**（需应用在 AGC 建档，审核门槛高，压测类工具大概率被驳回）。
> 实操上最省事：给谁装，就让谁的手机连你这台电脑，用自动签名直接 Run。

---

## 第 6 步：常见报错对照表

| 现象 / 报错 | 原因 | 解决 |
| --- | --- | --- |
| 设备列表里没有手机 | USB 调试没开 / 线是纯充电线 / 驱动没装 | 换线、重开 USB 调试、手机弹窗点「始终允许」 |
| `hdc` 不是内部或外部命令 | hdc 不在 PATH | 用 DevEco 内置 Terminal，或到 `<DevEco安装目录>/sdk/default/openharmony/toolchains/` 下执行 |
| `install failed due to grant request permissions failed` | 签名 Profile 不含这台设备 | 重做第 3 步自动签名（手机保持连接状态再点） |
| `error code 9568320 / 9568289` | 签名不匹配、设备 UDID 未登记 | 重新自动签名；确认登录的账号就是签名账号 |
| `The type of the target device does not match` / 提示 API 版本过高 | 手机系统低于工程基线（本项目基线为 API 12 / HarmonyOS 5.0） | 升级手机系统到「设置→系统和更新→软件更新」最新版；或告诉我手机版本，我把 `compatibleSdkVersion` 调低并替换个别新接口 |
| 编译报 `Cannot find module '@kit.xxx'` | SDK 版本较老，缺对应 Kit | 升级 SDK，或告诉我具体报错，我改成等价旧接口 |
| 安装成功但打开白屏 | `main_pages.json` 或入口配置异常 | 看 DevEco Log 面板的 `TrafficStress` 标签日志 |

---

## 首次使用注意

- 压测会**真实消耗流量**，请先确认当前是 Wi-Fi，或用 100MB 小额度试跑
- 达到设定额度会**自动停止**；切到后台会**自动暂停**（鸿蒙后台管控严格，属正常设计）
- APP 内统计为应用内请求字节数，**与运营商计费有误差，不能作为计费依据**
- 只对公开测速节点或自有/已授权服务器压测，禁止对第三方未授权地址压测

---

## 附：本机已验证的命令行构建链路（Windows / DevEco Studio 26.0.0.865）

已实测环境：DevEco Studio `26.0.0.865`，内置 SDK `API 26 / platformVersion 26.0.0`，
内置 hvigor `6.26.9`、node `v24.14.1`。

环境变量（已写入用户级环境变量）：

| 变量 | 值 |
| --- | --- |
| `DEVECO_HOME` | `C:\Program Files\Huawei\DevEco Studio` |
| `DEVECO_SDK_HOME` | `C:\Program Files\Huawei\DevEco Studio\sdk` |
| `NODE_HOME` | `C:\Program Files\Huawei\DevEco Studio\tools\node` |
| `Path` 追加 | `...\sdk\default\openharmony\toolchains`、`...\tools\ohpm\bin`、`...\tools\hvigor\bin`、`...\tools\node` |

构建命令（在工程根目录执行）：

```bat
hvigorw assembleHap --mode module -p product=default -p buildMode=debug --no-daemon
```

产物：`entry/build/default/outputs/default/entry-default-unsigned.hap`（215 KB）

> 未配置签名时产物为 `-unsigned.hap`，无法安装到真机。
> 在 IDE 里启用「自动生成签名」后，同名目录会生成 `entry-default-signed.hap`。

安装：

```bat
hdc list targets
hdc install -r entry\build\default\outputs\default\entry-default-signed.hap
```

