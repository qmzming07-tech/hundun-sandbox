# review/：基于文件交接的快速审查接口

Claude Code 主写代码，GPT-6.3 Astra（或任何审查者）只审不改。双方不直接调用对方，全部通过这里的文件交接：
手动把审查包贴给 Astra 能用，以后接入 CI 自动调用也能用，格式不变。

```
review/
  CHECKLIST.md         固定审查清单
  REDLINES.md          设定红线
  result.schema.json   审查结论的 JSON 格式
  packets/<编号>.md     审查包（tools/make_review_packet.py 生成，审查者的输入）
  results/<编号>.json   审查结论（审查者产出）
```

## 流程

1. 写代码的一方生成审查包：
   `python3 tools/make_review_packet.py --base main --goal "本次改动的目标"`
   会生成 `review/packets/0001.md`（编号自动递增），内含目标、完整 diff、AGENTS.md、清单、红线、涉及的设定条目与原文、测试结果、输出格式说明。
2. 把这一个文件完整交给审查者。审查者按包末尾的格式只输出一段 JSON，保存为 `review/results/0001.json`。
3. 校验结论：`python3 tools/check_review_result.py review/results/0001.json`
   - 格式不对：退出码 2，退回审查者重写。
   - 存在 blocker：退出码 1，**不得合并**。
   - 其余：退出码 0。
4. 写代码的一方对每条 finding 要么修改，要么在 PR 中写明不改的理由，由项目负责人裁决。分歧较大时写成 ADR（docs/adr/）。
