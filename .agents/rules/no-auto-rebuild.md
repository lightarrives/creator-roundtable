---
trigger: always_on
description: 未明确要求时不要自动重新编译打包桌面端应用
---

# 编译与构建规则

- 除非用户明确要求「重新编译」「构建」「打包」或「重启应用」，否则**不要**在每次修改代码后自动执行 `flutter build macos`、`xcodebuild` 或重启 `.app` 程序。
- 常规代码修改完成后，仅运行静态分析（`flutter analyze`）和必要的单元测试（`flutter test`）验证即可。
