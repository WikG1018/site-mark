# 工程印记发布检查清单

这份清单适用于每个正式版本，不绑定具体版本号。自动检查全部通过只代表代码和安装包具备发布条件；拍照、系统文件选择器、后台调度等仍需在真机完成关键验收。

Agent 执行仓库内开发任务时，请同时阅读仓库根目录的 [`NEXT_AGENT_PROMPT.md`](../NEXT_AGENT_PROMPT.md)。

v1.0 真机回归勾选表见 [`verification-v1.0.0-device.md`](verification-v1.0.0-device.md)（适用于已发布的 1.0 维护，而非“尚未发版”）。

## 一、版本与分支

- `pubspec.yaml` 的版本号和构建号已递增，关于页面的备用版本同步更新（含 `about_section_screen_test.dart` 中硬编码的 `版本+构建号` 断言）。
- 发布标签必须为 `v<版本号>`，例如 `version: 0.8.1+12` 对应 `v0.8.1`；鸿蒙原生版发布标签为 `native-v<版本号>`，与 `AppScope/app.json5` 的 `versionName` 一致。
- 标签指向的提交必须已经进入 `main`，不得从未合并的功能分支直接发布。
- 发布说明准确列出新增功能、修复内容、已知限制和升级注意事项。
- **当前代码版本：Android `v1.0.37`；鸿蒙 `native-v1.0.14`（未签名 HAP）。** 本版统一玻璃悬浮控件，修复导航拖动及预览切换闪帧。不新增数据库迁移，仍为 v17；备份仍为 v5/v6。厂商真机手感回归仍需执行，不能用自动测试或模拟器通过替代。正式资产与 Latest 状态以对应 Release 为准。

## 二、自动化检查

以下项目由 GitHub Actions 的 CI 和发布工作流执行：

- Python 工具测试、启动图标资源校验、发布标签与版本一致性校验。
- Dart 格式检查、`flutter analyze`、全部 Flutter 单元与组件测试。
- 重新生成 Pigeon 系统桥接代码并检查仓库是否存在生成漂移。
- Rust `fmt`、`clippy -D warnings` 和全部测试。
- Android 系统桥接模块单元测试。
- CI 同时构建 Debug APK 和无正式签名的 Release 变体，提前发现仅发布构建才出现的问题。
- 标签发布时构建正式签名的 arm64 与 universal APK。
- Android 应用内更新（D-026）：验证两种已安装变体各自匹配；完整下载/取消/断网/磁盘不足/摘要失败有明确反馈；首次授权、拒绝授权、返回后安装可继续；错误包名、签名及较低版本代码必须阻止安装。检查 `REQUEST_INSTALL_PACKAGES` 仅用于用户主动确认的系统安装。
- 使用 `apksigner` 验证两个 APK 的签名有效且证书一致。
- 使用 `aapt2` 验证包名、版本号、版本代码、最低/目标 Android 版本和 ABI。
- 验证发布 APK 包含 NAS 同步所需的 `INTERNET` / `ACCESS_NETWORK_STATE`（D-023 修订），且不含相机、后台定位或广泛读取相册权限。
- iOS（Phase 1 起）：`ci.yml` 的 `ios` job 在 macOS runner 依次执行 `swift test --package-path packages/sitemark_system_api/ios`（Swift 桥 XCTest）、`flutter build ios --no-codesign --release`，再用 PlistBuddy 校验 Info.plist——版本号与 `pubspec.yaml` 一致、相机/定位/相册用途声明存在、BGTaskSchedulerPermittedIdentifiers 与 Dart 侧任务 identifier 一致、麦克风与蓝牙键不存在——产物留档；TestFlight / App Store 发版检查待 Apple Developer 账号到位后另立章节。
- iOS 应用图标与 Android 同源：`ios/Runner/Assets.xcassets/AppIcon.appiconset` 使用
  `tool/generate_launcher_icon.py` 产出的 `assets/branding/sitemark-icon.png`
  （1024×1024 全出血单尺寸声明）。品牌视觉变更时，先重跑生成器，再同步刷新该图标文件。
- 为最终 APK 生成 `SHA256SUMS.txt`。

本地复核可运行：

```text
python -m unittest tool.test_generate_launcher_icon tool.test_verify_launcher_icon_resources tool.test_verify_release_tag
python tool/verify_launcher_icon_resources.py
dart format --output=none --set-exit-if-changed lib test pigeons packages/sitemark_system_api/lib
flutter analyze
flutter test
cargo fmt --manifest-path rust/Cargo.toml --check
cargo clippy --manifest-path rust/Cargo.toml --all-targets -- -D warnings
cargo test --manifest-path rust/Cargo.toml
android/gradlew -p android :sitemark_system_api:testDebugUnitTest
flutter build apk --debug
flutter build apk --release
```

## 三、拍照与后台处理真机验收

- 连续拍摄至少 10 张：系统相机应快速打开，返回后表单立即可继续使用，现场、内容和拍摄人保留，备注按设计清空。
- 观察记录从等待、处理中到完成；列表状态应自动刷新，缩略图最终切换为水印成片。
- 在处理过程中切到后台、从最近任务划掉应用并重新打开，记录应继续处理或由启动恢复重新调度。
- 系统相机取消、不可用或照片处理失败时，界面不得显示底层异常；原图已保留时必须明确告知并允许重新处理。
- 原图缺失与原图校验不一致应显示不同的可操作提示，不得继续生成可能误导的工程记录。
- 系统相册中同一照片编号只保留一份最新水印成片。
- 建议在至少两类以上厂商相机上抽查（例如小米/Redmi、OPPO/一加、vivo、Samsung、Pixel）。

后台启动时间由 Android 和厂商系统控制；“强行停止”会暂停计划任务，直到用户再次打开应用。

## 四、备份与恢复真机验收

新增时间/相册功能发版前追加：

- 新拍默认使用实际时间；手动选择时间只影响当前水印，下一张恢复自动；原图、编号和文件名不改动。
- 已有照片修改/恢复自动时间后重新生成正常；原图清理后仍拒绝重新生成。
- 相册 JPEG/PNG 单张、多张、取消、部分不可读、超限、空间不足与导入中杀进程；成功项保留、失败项明确提示、重启后任务收敛。
- 导入读取 EXIF 时间/位置，无时间时注明并使用导入时间，无位置不填当前定位；详情来源和手动时间可见。
- schema v6 备份恢复后时间及来源不丢失，v1–v5 仍兼容；当前鸿蒙拒绝 v6。保留正式版覆盖升级验证，不把 Debug/模拟器结果替代真机结论。

- 从项目详情和“设置 → 备份与恢复”发起备份时，应进入同一套项目选择和完整性检查流程。
- 空白项目可备份并恢复项目说明、水印设置等元数据。
- 存在处理中照片时必须阻止备份；存在失败照片时必须明确提示遗漏数量并由用户确认。
- 分别验证单项目、多项目、包含原图和不包含原图四种备份。
- 备份生成后应打开 Android 系统保存面板；取消保存不能提示成功，并应保留“再次保存”和“分享”。
- 保存大体积备份时不应出现明显内存峰值或界面卡死。
- 恢复前应显示预览；普通照片分享 ZIP 必须被拒绝，损坏或不兼容备份应给出明确提示。
- 多项目恢复任一项目失败时应整体回滚；中途结束应用后，重新打开应清理半成品和临时文件。
- 删除项目不应删除已经保存到 Android 系统相册的照片。
- 导入/恢复失败的界面提示不得包含私有路径或原始异常字符串。

## 五、界面与兼容性抽查

- v1.0.37：从未选中的标签起拖、反向切换和取消；检查多选栏与导航框线对齐、更新提醒避让新建按钮。成片与原图来回切换不误开旧图，缺失、清理、换记录后不保留过期画面。

- v1.0.36：检查跨日期分页、全选后取消、反复翻看照片、连续点击重新处理；详情和批量清理原图时，撤销或提示被替换后应保留原图。检查首页提醒到关于页下载、授权后返回和安装的完整流程。

- v1.0.35：进入项目中途返回、保存水印设置或重新生成时返回，应只退一层。连续慢滑、反向翻页、双指缩放和长图双击不锁死、不闪屏。成片缺失时核对原图标签，显式切回成片不得看到原图。千条记录基准见[动效与材质规范](motion-and-material-spec.md#9-验证纪律)。

- v1.0.34：项目/全部记录/设置间点击与横向拖动切换，取消拖动不切页；轻微与惯性滚动不反复收放工具栏。自动检查开关跨重启保持，更新提醒不遮挡新建按钮，点击直接进入可下载版本；覆盖离线、关闭和 24 小时限频。

- 在 360 dp 宽度、系统大字体、浅色/深色主题和中文/英文下检查主要页面无溢出或遮挡。
- 检查项目列表、记录列表、筛选、搜索、编辑模式、详情、全屏查看和返回逻辑。
- 检查 Hero 图片转场、页面返回和全屏缩放无闪烁、黑帧或重复动画。
- 检查定位未授权、近似定位、精确定位、通知开关和应用设置跳转。
- 检查圆形、圆角矩形和主题图标遮罩下的启动图标，以及 Android 12 及以上启动画面。
- 至少执行一次覆盖安装，确认已有项目、记录、设置和私有原图不丢失。

## 六、发布产物

- arm64 APK、universal APK 与 `SHA256SUMS.txt` 均已上传到同一 GitHub Release。
- Release 标题统一为 `SiteMark <标签>`（Android）或 `SiteMark 鸿蒙原生版 <版本号>`（HarmonyOS NEXT）；Android 标题由发布工作流自动生成。
- 发布资产统一按 `sitemark-<标签>-<变体>.<扩展名>` 命名，例如 `sitemark-v1.0.29-arm64.apk`、`sitemark-native-v1.0.14-unsigned.hap`。
- `README.md` 与 `README_EN.md` 的版本号、徽章、下载链接和 Latest/Pre-release 状态必须保持一致；更新其中一个时同步另一个。
- Release 页面显示的标签、版本说明和文件名一致。
- 随机下载一个发布 APK，重新校验 SHA-256、签名、版本和安装升级。
- 发布后记录真机型号、Android 版本、测试时间、关键结果和仍需观察的系统调度限制。
