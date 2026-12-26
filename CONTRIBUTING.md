# 开发与贡献

[返回首页](README.md) · [排课指南](docs/guide.md) · [课程库格式](docs/catalog.md) · [评分详解](docs/scoring.md)

CoursePlanner 是一个 Swift Package Manager 项目。界面使用 SwiftUI 和 AppKit，排课引擎和测试可独立于真实课程库运行。

## 本地开发

使用搭载 Apple 芯片的 Mac、macOS 26 或更高版本，以及带 Swift 6.2 或更高版本和 macOS 26 SDK 的 Xcode。在仓库根目录运行下列命令。

```sh
swift --version
xcrun --sdk macosx --show-sdk-version
swift test -c release
./script/build_and_run.sh
```

构建脚本会编译程序、生成图标、组装应用包、临时签名并启动。首次运行出现「选择本地课程库」是正常现象。需要验证交互时，请使用[虚构的最小样例](docs/catalog.md#试用样例)，将 JSON 保存在仓库外。

| 命令 | 用途 |
| --- | --- |
| `./script/build_and_run.sh --preview` | 用独立应用标识启动调试预览，课程库和设置与常规版本分开 |
| `./script/build_and_run.sh --debug` | 使用 LLDB 调试 |
| `./script/build_and_run.sh --logs` | 查看进程日志。分享前检查输出中是否包含个人信息 |
| `./script/build_and_run.sh --verify` | 构建并检查进程是否运行。若同时开着另一份应用，仍需确认新窗口是否正常 |
| `swift test -c release --filter DiversityTests` | 验证首选覆盖、真实周次、同分教学班轮换、推荐顺序和差异摘要 |
| `swift test -c release --filter exhaustiveCrossCheck` | 对照小规模穷举结果验证搜索和排序 |

## 代码地图

| 需要调整的行为 | 从这里开始 |
| --- | --- |
| 打开课程库、切换本地存档 | [Launch.swift](Sources/CoursePlanner/App/Launch.swift)、[Catalog.swift](Sources/CoursePlanner/Models/Catalog.swift)、[Archive.swift](Sources/CoursePlanner/Models/Archive.swift) |
| 优先级、选班顺位、权重继承 | [Preferences.swift](Sources/CoursePlanner/Models/Preferences.swift)、[Choice.swift](Sources/CoursePlanner/Models/Choice.swift)、[LocalWeights.swift](Sources/CoursePlanner/Models/LocalWeights.swift) |
| 时间代价、空档、每周峰值 | [Scoring.swift](Sources/CoursePlanner/Models/Scoring.swift)、[Weekly.swift](Sources/CoursePlanner/Models/Weekly.swift) |
| 候选班级、冲突传播和搜索剪枝 | [Domains.swift](Sources/CoursePlanner/Services/Domains.swift)、[Solver.swift](Sources/CoursePlanner/Services/Solver.swift) |
| 候选保留、差异统计和首选覆盖、推荐顺序 | [Shortlist.swift](Sources/CoursePlanner/Services/Shortlist.swift)、[Diversity.swift](Sources/CoursePlanner/Services/Diversity.swift)、[Portfolio.swift](Sources/CoursePlanner/Services/Portfolio.swift) |
| 规则试排、方案差异摘要 | [RuleTrial.swift](Sources/CoursePlanner/Services/RuleTrial.swift)、[PlanDifference.swift](Sources/CoursePlanner/Views/PlanDifference.swift) |
| 方案复核、还原收藏 | [Plan.swift](Sources/CoursePlanner/Models/Plan.swift)、[Planner.swift](Sources/CoursePlanner/Stores/Planner.swift) |
| 课表布局、弹窗、导出 | [Views](Sources/CoursePlanner/Views)、[Export.swift](Sources/CoursePlanner/Services/Export.swift) |

### 修改排课算法时

- **周次与节次**。每个时段用 16 位掩码表示教学周。只有星期、节次和周次都相交才会冲突。更新冲突判断时，同时检查单双周、同日多时段和跨周实验。
- **硬限制**。新限制应同时覆盖候选筛选、搜索、试排和 `Plan.checked` 的独立复核，防止旧收藏绕过新规则。
- **剪枝**。后续加入的课可能填补空档。不能直接把当前空档数当作最终代价下界。修改下界后运行[穷举交叉验证](NativeTests/Verification.swift)。
- **多方案排序**。用[多样性测试](NativeTests/DiversityTests.swift)分别验证首套分数与后续覆盖。用两门课对调时段、多个同分班级同时换班、有限名额下多项并列首选等用例检查差异统计。用 `Plan.checked` 复核换班后的结果。
- **存档**。班级编号依赖输入顺序，课程库标识来自原始文件内容。测试无效导入能否保留原库，以及换库后旧备份是否会被拒绝。

## 构建安装包

```sh
./script/build_and_run.sh --package
```

产物位于 `outputs/CoursePlanner-<版本>.pkg`。当前版本生成 `CoursePlanner-4.1.0.pkg`。双击后可选择仅为当前用户安装，或安装到全系统的“应用程序”目录。

[构建脚本](script/build_and_run.sh)在应用签名前移除调试符号和其中的本机路径。[打包脚本](script/installer.sh)使用 `pkgbuild` 和 `productbuild` 生成通用版安装包。当前应用使用本机临时签名，PKG 未使用 Developer ID 签名，也未经过 Apple 公证。

脚本用 `xar --distribution` 重新封装未签名的外层容器，排除构建者的用户名、用户组和扩展属性。随后展开最终 PKG，核对应用标识、版本、签名和可执行文件，并确认应用资源目录中只有图标文件。若将来加入正式签名，必须先完成封装，再签名和公证，最后对实际发布的文件计算 SHA-256。

## 提交前检查

1. 说明改动解决的具体场景。报告排课问题时，给出最小的虚构时段组合、硬限制、权重、预期和实际结果。
2. 运行 `swift test -c release`。界面变更请检查深浅外观、空清单、无法排齐、切换方案和重新打开应用的表现。
3. 用 `git diff --cached --check` 和 `git diff --cached --stat` 核对提交范围。勿提交个人课程库、导出的课表、备份、签名凭证或未脱敏日志。
4. 修改文档时，核对菜单文案、相对链接和示例数值。同步更新受影响的使用说明或评分示例。

### 更新截图

在独立预览中加载完全虚构的数据，使用真实窗口拍摄。截图前替换全部课程、代码、教师、地点和偏好，只保留应用窗口或相应的面板，避免桌面、文件路径、账号和通知进入画面。公开前分别检查画面内容与文件元数据。

图片保存在 [docs/images](docs/images)，同一界面的两种外观分别使用 `-light.png` 和 `-dark.png`。README 用 `picture` 选择外观，以浅色图作为回退。新增图片时仅在 [忽略规则](.gitignore) 中放行已核对的具体文件名，并为图片写清楚展示的设置或结果。
