# sim/：模拟层

阶段 1 开始填充：世界网格（每 chunk 一份 PackedInt32Array，chunk 固定 32×32 格）、X 轴环形取模、
统一的每帧毫秒预算任务队列、差分存档（带版本号与迁移）。

规定：可以依赖 core/，不得依赖 game/；与渲染分离，可在 headless 下测试。
