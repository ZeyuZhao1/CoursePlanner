# CoursePlanner · 排课助手

一款原生 macOS 离线排课工具。导入本地课程库，选好想上的课，比较每套课表的作息、老师和教学班。

**[下载 macOS 安装包 · v4.1.0](https://github.com/ZeyuZhao1/CoursePlanner/releases/download/v4.1.0/CoursePlanner-4.1.0.pkg)**　[安装说明](#快速开始) · [发布说明与校验值](https://github.com/ZeyuZhao1/CoursePlanner/releases/tag/v4.1.0) · [更新日志](CHANGELOG.md)

适用于 Apple 芯片的 Mac，需 macOS 26 或更高版本。安装包无需 Xcode，未使用 Developer ID 签名，也未经过 Apple 公证。

**4.1.0 · 综合推荐**　首套保留本轮找到的最佳方案。后续推荐会考虑已经展示过的作息和选课组合，让不同的并列首选有机会出现。按 ⌘K，直接查看每套相对方案 1 的变化。

[课程库格式与试用样例](docs/catalog.md) · [排课指南](docs/guide.md) · [评分详解](docs/scoring.md) · [开发与打包](CONTRIBUTING.md)

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/images/timetable-dark.png">
  <img alt="排课助手主窗口。8 门课共 20 学分，周一到周四上课，周五全天留空，周三只有单周上晚课。" src="docs/images/timetable-light.png" width="100%">
</picture>

*截图均来自 4.1.0 的原生窗口，课程、教师、地点和排课偏好均为虚构。通用版不附带课程库。*

## 快速开始

### 安装通用版

1. 下载 [CoursePlanner-4.1.0.pkg](https://github.com/ZeyuZhao1/CoursePlanner/releases/download/v4.1.0/CoursePlanner-4.1.0.pkg)。可在[发布页](https://github.com/ZeyuZhao1/CoursePlanner/releases/tag/v4.1.0)核对文件的 SHA-256。升级前请退出旧版，保留原始课程库并备份设置与收藏。
2. 双击安装包，选择为当前用户或本机所有用户安装。完成后，在“应用程序”中打开 **CoursePlanner**。
3. 如果 macOS 无法验证开发者，请先阅读[Apple 的安全提示](https://support.apple.com/zh-cn/102445)。也可以[从源码运行](#从源码运行)。

### 第一次排课

1. **导入课程库。** 首次启动选择本地 JSON 文件。没有课程库时，可先复制[两班试用样例](docs/catalog.md#试用样例)，验证权重如何改变选班结果。
2. **添加课程。** 按 ⌘N 搜索并多选。点开左侧的课程，设置优先级、教师顺位或替代课程。
3. **设置规则。** 按 ⌘, 打开「排课规则」。在「每周上限」中试排，点「保存并排课」应用变更。
4. **对比与保存。** 按 ⌘K 对比方案，点爱心收藏。右上角的导出菜单可保存课表图片、CSV 明细或设置备份。

## 周五留空，还是避开所有早八？

这份演示清单排出了 **20 套推荐、7 种作息、12 种时段分布和 20 种选课组合**。先看下面三套，8 门课都排齐了，学期内都有 8 天晚课。

| 方案 | 最想保留什么 | 早八天数 | 周五全天无课 | 总代价 ↓ |
| --- | --- | ---: | ---: | ---: |
| 1 | 每周五留空，体育选羽毛球 | 16 天 | 16 周 | 1,848 |
| 4 | 避开所有早八，接受周五下午上课 | 0 天 | 0 周 | 2,952 |
| 5 | 保持方案 1 的作息，体育换成并列首选的网球 | 16 天 | 16 周 | 1,848 |

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/images/overview-dark.png">
  <img alt="4.1.0 对比方案。方案 4 比首套少 16 天早八、多 16 天到校，方案 5 改选网球，分数与首套相同。" src="docs/images/overview-light.png" width="100%">
</picture>

为什么方案 5 和首套同分，却排在方案 4 后面？「综合推荐」会优先展示不同的取舍。可以[并排查看换了哪些班](docs/scoring.md#一次实际的取舍)，或到[首选覆盖](docs/guide.md#查找并列首选)找指定老师和体育项目。

## 把限制和偏好分开设置

| 想达到的效果 | 在哪里设置 |
| --- | --- |
| 每周晚课不得超过一天，即使这样排不齐 | 「排课规则 → 每周上限」按实际教学周逐周检查 |
| 希望周五留空，也愿意为了更好的老师让步 | 「时间偏好」给周五设权重，「选班权重」选联合加权 |
| 某门课很看重老师，其他课随意 | 点开该课的「老师」，标好顺位后单独调权重 |
| 两个体育项目都喜欢，希望推荐里都能看到 | 都设为首选，在「对比方案 → 首选覆盖」找对应课表 |
| 只有某门课不能在某个时段上 | 用这门课的「本课禁排」，其他课程仍能使用这段时间 |

| [查看 16 周试排结果](docs/guide.md#每周上限) | [为一门课设置两位首选老师](docs/guide.md#单课偏好) |
| :---: | :---: |
| <picture><source media="(prefers-color-scheme: dark)" srcset="docs/images/weekly-dark.png"><img src="docs/images/weekly-light.png" alt="试排逐周列出早八和晚课天数，演示中只有单周有晚课。" width="430"></picture> | <picture><source media="(prefers-color-scheme: dark)" srcset="docs/images/teachers-dark.png"><img src="docs/images/teachers-light.png" alt="两位老师并列首选，单课老师权重为 85，可恢复全局值 32。" width="430"></picture> |

## 数据与边界

- 课程库由你提供，排课、收藏和导出均在本机完成。应用不连接教务系统，也不会提交选课或更新余量。
- 当前支持 16 个教学周、每周 7 天、每天 11 节。单双周、分段周次与多次上课均按实际时段检查。
- 换电脑前请同时保留**原始课程库和设置备份**。备份与课程库文件内容绑定。[查看恢复步骤和常见问题](docs/guide.md#备份与恢复)。

## 从源码运行

需要支持 Swift 6.2 和 macOS 26 SDK 的 Xcode。项目使用 SwiftUI、AppKit 和 Swift Package Manager，无第三方运行时依赖。

```sh
git clone https://github.com/ZeyuZhao1/CoursePlanner.git
cd CoursePlanner
./script/build_and_run.sh
```

如需自行生成 PKG，请查看[构建安装包](CONTRIBUTING.md#构建安装包)。
