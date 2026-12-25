# CoursePlanner · 排课助手

一款原生 macOS 离线排课工具。把同一份选课清单排成多套课表，看看换一个教学班能少上几次早八，或是腾出一整天。

[快速开始](#快速开始) · [课程库格式与试用样例](docs/catalog.md) · [排课指南](docs/guide.md) · [评分详解](docs/scoring.md) · [开发与打包](CONTRIBUTING.md)

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/images/timetable-dark.png">
  <img alt="排课助手主窗口。8 门课共 20 学分，周一到周四上课，周五全天留空，周三只有单周上晚课。" src="docs/images/timetable-light.png" width="100%">
</picture>

*图中是 macOS 原生应用的实际运行画面。所有课程、教师、地点和偏好均为虚构演示内容。*

## 快速开始

需要 Apple 芯片的 Mac、macOS 26 或更高版本，以及支持 Swift 6.2 和 macOS 26 SDK 的 Xcode。项目使用 SwiftUI、AppKit 和 Swift Package Manager，无第三方运行时依赖。

```sh
git clone https://github.com/ZeyuZhao1/CoursePlanner.git
cd CoursePlanner
./script/build_and_run.sh
```

1. **导入课程库。** 首次启动选择本地 JSON 文件。没有课程库时，可先复制[两班试用样例](docs/catalog.md#试用样例)，验证权重如何改变选班结果。
2. **添加课程。** 按 ⌘N 搜索并多选。点开左侧的课程，设置优先级、教师顺位或替代课程。
3. **设置规则。** 按 ⌘, 打开「排课规则」。在「每周上限」中试排，点「保存并排课」应用变更。
4. **对比与保存。** 按 ⌘K 对比方案，点爱心收藏。右上角的导出菜单可保存课表图片、CSV 明细或设置备份。

想安装到“应用程序”目录，可按[安装包构建说明](CONTRIBUTING.md#构建安装包)生成本地 PKG。

## 周五留空，还是避开所有早八？

下表中的方案 1 和方案 8都排齐了 8 门课，也都只有 8 天晚课。选 **方案 1**，每周二要上早八，但 16 个周五都能空出来。选 **方案 8**，全学期没有早八，代价是每周多到校一天。

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/images/overview-dark.png">
  <img alt="同一清单的方案对比。方案 1 有 16 天早八、64 天到校，方案 8 没有早八、80 天到校。" src="docs/images/overview-light.png" width="100%">
</picture>

「综合推荐」会把不同首选和作息放到前面。想只看分数，可以按「总代价最低」重排。点开[这两套方案的算分过程](docs/scoring.md)，能看到每项偏好如何影响结果。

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
