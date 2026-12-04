#import "style.typ": *
#import "rivet/rivet.typ": *

#show: setup

#align(center)[
  #v(18mm)
  #text(size: 25pt, weight: "bold")[Tile NPU 指令集手册]
  #v(5mm)
  #text(size: 14pt)[Tile-oriented ISA]
  #v(12mm)
  #line(length: 55%, stroke: 1.2pt + rgb("446e9b"))
  #v(8mm)
  *版本 1.0*
  #v(5mm)
  规范性草案
  #v(18mm)
  本手册描述 Tile NPU 的物理指令集.
]
#outline()

= 前言

本手册定义 Tile NPU 的物理指令集 (Tile-oriented ISA).

手册按功能组织: @overview 描述编程模型和架构状态并给出指令分类; @scalar-sync 至 @quantization 按指令族定义语义; @instructions 汇总全部已命名指令.

记法约定:
+ 指令助记符, 寄存器名与字段名使用等宽字体 (如 `vadd`, `a0`, `rows`)
+ 花括号表示该位置可取的一组文本, 并展开为所有对应的助记符. 例如 `{t,a}{load,store}` 表示 `tload`, `tstore`, `aload` 和 `astore`.
+ 汇编指令按目的操作数在前, 源操作数在后的顺序书写; 多个源按指令语义排列, scale, 索引和 mask 等附加源通常排在数据源之后.
+ 指令表的 Operation 列用赋值式描述每条指令的效果. 式子里的下标默认取遍目的寄存器的整个有效区域, 如 `D[i,j] = A[i,j] + B[i,j]` 表示对所有 `i`, `j` 逐元素相加. 矩阵使用 `[i,j]`, 向量使用 `[j]`; 同一表达式兼写矩阵与向量形式时使用 `[p]`. `D` 为目的操作数, `A`, `B`, `S` 为源操作数. 例如 `ainsert.row` 的 `D[rd,j] = S[j]` 对应 `aD[rd,j] = vS[j]`.

指令表与伪代码中的通用操作数记号:

#manual-table(
  columns: (1.2fr, 5fr),
  caption: [通用操作数记号],
)[
  | 记号                         | 含义                                                                                    |
  | ---------------------------- | --------------------------------------------------------------------------------------- |
  | `D`                          | 目的寄存器, 对应汇编操作数 `tD`, `aD`, `vD`, `cD`                                       |
  | `A`, `B`                     | 第一, 第二源寄存器, 对应 `tA`, `tB`, `aA`, `aB`, `vA`, `vB`                             |
  | `S`                          | 单源、广播向量源或累加器源 `cS`                                                         |
  | `M`                          | mask 操作数, 每个元素用作一个选择条件                                                   |
  | `cfgD`, `cfgS`               | 由助记符选定的配置池 (`MC`、`VC` 或 `MD`) 中的目的槽和源槽                              |
  | `imm`                        | 立即数                                                                                  |
  | `xS`, `xBase`                | Scalar 源操作数 (寄存器编号); 其值记为 `x[xS]`, `x[xBase]`                              |
  | `x[r]`                       | Scalar 寄存器 `r` 的值                                                                  |
  | `xBounds`, `xLen`, `xDelta`  | mask 边界操作数 (Scalar): 打包行列数 / 长度 / 有符号偏移, 见 @elementwise 的 mask 小节  |
  | `[i,j]`                      | 矩阵元素索引                                                                            |
  | `[j]`                        | 向量 lane 索引                                                                          |
  | `[p]`                        | position, 矩阵与向量共用表达式的元素坐标: 矩阵为 `[i,j]`, 向量为 `[j]`                  |
  | `[rd,j]`, `[rs,j]`           | 行操作选中的目的 / 源行号                                                               |
]

Operation 列使用的函数记号:

#manual-table(
  columns: (1.6fr, 5fr),
  caption: [Operation 函数记号],
)[
  | 记号                       | 含义                                                          |
  | -------------------------- | ------------------------------------------------------------- |
  | `min(A, B)`, `max(A, B)`   | 逐元素取小/取大; 浮点按 IEEE 754 minNum/maxNum 语义           |
  | `shl(A, B)`, `shr(A, B)`   | 逻辑左/右移; 移位量取 $B$ 的低 $log_2 w$ 位 ($w$ 为元素位宽)  |
  | `sra(A, B)`                | 算术右移 (符号填充); 移位量同上                               |
  | `abs(A)`                   | 逐元素绝对值                                                  |
  | `not`,`and`, `or`, `xor`   | 逐元素按位取反/与/或/异或                                     |
  | `quant_q8s32(...)`         | 量化函数, 定义见 @quantization                                |
  | `fma(A, B, C)`             | 融合乘加 $A × B + C$, 单次舍入; 仅 f32                        |
  | $sum_j$, $min_j$, $max_j$  | 对下标 $j$ 规约: 求和/取小/取大                               |
  | $"sumsq"_j$                | 对下标 $j$ 求平方和                                           |
  | $max_j abs(...)$           | 对下标 $j$ 取绝对值最大                                       |
  | $op("argmax")_j$           | 对下标 $j$ 取最大值索引                                       |
  | `unordered(A, B)`          | IEEE unordered 比较: 任一操作数为 NaN 时为真                  |
  | `mask(c)`                  | Vec32 比较 mask: `c ? 0xffffffff : 0`                         |
  | `f32(A)`                   | 转换为 f32                                                    |
  | `sign_ext(A)`              | 符号扩展                                                      |
  | `sext(v)`, `zext(v)`       | 有符号扩展 / 零扩展                                           |
  | `bf16_to_f32(imm)`         | 将 16-bit BF16 位模式零扩展并左移 16 bit 得到 `f32`           |
  | `exp2_approx(A)`           | f32 近似 $2^x$; 规则见 "近似特殊函数" 小节                    |
  | `rcp_approx(A)`            | f32 近似 $1 / x$; 同上                                        |
  | `rsqrt_approx(A)`          | f32 近似 $1 / sqrt(x)$; 同上                                  |
  | `decode_scalar(xS)`        | 截取 Scalar 寄存器 `xS` 的低 32 bit, 按指令元素类型解释       |
  | `tree_reduce(...)`         | 相邻两两规约树, 定义见 @reduce-areduce                        |
  | `add_f32_rne(a, b)`        | f32 加法, 单次 RNE 舍入, 定义见 @reduce-areduce               |
  | `pair_max`/`pair_min`      | 规约取大/取小, 定义见 @reduce-areduce                         |
  | `absmax_leaf(x)`           | NaN 视为 +0, 否则取绝对值, 定义见 @reduce-areduce             |
]

= 指令集概览 <overview>

== 编程模型 <model>

本节描述执行主体、架构状态、指令执行和内存可见性.

=== 架构状态

==== 数据寄存器

#manual-table(
  columns: (0.9fr, 0.9fr, 1.4fr, 1.7fr, 2.1fr),
  caption: [数据寄存器与数据域],
)[
  | 寄存器类型  | 汇编名称   | 物理/逻辑容量                                      | 绑定配置 (复位默认)       | 主要用途                                   |
  | :---------: | :--------: | -------------------------------------------------- | ------------------------- | ------------------------------------------ |
  | Tile        | `t0..t31`  | $32 times 32 times 8$ bit #linebreak() $= 1$ KiB   | `(mc_id, md_id) = (0,0)`  | 矩阵输入, 权重与量化中间结果               |
  | Acc         | `a0..a15`  | $32 times 32 times 32$ bit #linebreak() $= 4$ KiB  | `(mc_id, md_id) = (0,0)`  | 通用 32-bit 2D 矩阵 (VPU、DMA 与矩阵输出)  |
  | Vec32       | `v0..v31`  | $32 times 32$ bit #linebreak() $= 128$ B           | `(vc_id, md_id) = (0,0)`  | 行状态, scale, 规约结果, 向量计算输入输出  |
  | MatAcc      | `c0..c3`   | 逻辑 $32 times 32 times 32$ bit `i32`              | 无绑定 (自动锁存 shape)   | 矩阵乘与点积专用逻辑累加器                 |
  | Scalar      | `x0..x31`  | $64$ bit $= 8$ B                                   | 无                        | 访存基址, 循环, 索引, 标量 scale 与控制值  |
]

上述五类寄存器构成五个数据域. 标量域由 RV64IM 指令集操作 (见 @scalar-sync); 其余数据域的操作由本手册定义.

`Tile`、`Acc` 和 `Vec32` 只保存原始位模式 (8-bit 或 32-bit), 元素的算术类型由具体指令确定.

Tile、Vec32 和 Scalar 各有 32 个寄存器, Acc 有 16 个, MatAcc 定义 `c0..c3` 共 4 个. Tile、Acc 和 MatAcc 的最大尺寸为 32 行 $times$ 32 列, Vec32 为 32 lane; 有效尺寸 `rows`、`cols`、`len` 的合法范围为 $[1, 32]$.

`MatAcc` (`c0..c3`) 仅由 `mma` / `vmma` 写入、由 `adrain` / `vdrain` 读出. 每个 `cK` 维护状态 `(valid, rows, cols)`: 复位及 kernel 启动时 `valid = 0`; 执行 `mma.nt.zero` 或 `vmma.nt.zero` 时置 `valid = 1` 并按输入形状锁存 `rows` 和 `cols`.

==== 共享配置寄存器与绑定表

配置寄存器独立于数据寄存器, 分为 `MC`、`VC` 和 `MD` 三组, 每组 8 个槽位 (`0..7`):

#manual-table(
  columns: (1.2fr, 0.7fr, 1.1fr, 1.9fr, 2.0fr),
  caption: [共享配置寄存器],
)[
  | 配置组                | 汇编名称    | 适用数据域        | 配置字段                         | `0` 号只读默认值                                                                    |
  | :-------------------: | :---------: | :---------------: | -------------------------------- | ----------------------------------------------------------------------------------- |
  | `MC`: 2D 矩阵形状     | `mc0..mc7`  | Tile, Acc         | `rows` (6b), `cols` (6b)         | `rows = 32, cols = 32`                                                              |
  | `VC`: 1D 向量长度     | `vc0..vc7`  | Vec32             | `len` (6b)                       | `len = 32`                                                                          |
  | `MD`: 访存视图描述符  | `md0..md7`  | Tile, Acc, Vec32  | `stride_bytes` (s32), `tf` (1b)  | Tile: `32 B, tf=0` #linebreak() Acc: `128 B, tf=0` #linebreak() Vec32: `4 B, tf=0`  |
]

- *绑定机制*: 每个 `Tile` / `Acc` 寄存器保存绑定槽号 `(mc_id, md_id)` (各 3 bit), 每个 `Vec32` 寄存器保存 `(vc_id, md_id)` (各 3 bit). 指令执行时先按寄存器号读取绑定槽号, 再从对应配置组取得有效形状和访存视图.
- *复位与默认槽 `0`*: 复位及每次 kernel 启动时, 所有数据寄存器的绑定槽号置为 `(0, 0)`, 可写槽 `mc1..mc7`、`vc1..vc7` 和 `md1..md7` 清零 (零值形状视为未配置, 使用未配置形状槽触发 `CFG_USAGE_ERR`). `mc0`、`vc0` 和 `md0` 为只读默认槽; 合法编码下以 `0` 号槽为目的的配置写指令作为空操作忽略.
- *`md0` 默认步长*: 寄存器绑定 `md0` 时, 访存按指令所属数据域采用上表默认连续步长 (`32 B` / `128 B` / `4 B`, `tf = 0`). `md.copy` 以 `md0` 为源时复制 `(stride_bytes, tf) = (0, 0)`. 显式零步长视图可写入 `md1..md7`.

访存基址由访存指令中的标量寄存器 `xBase` 提供; 整块访存另带按域缩放的有符号偏移.

对 `Vec32` 一维内存视图, 元素字节地址定义为:

$ op("addr")(j) = "eff_addr" + j dot "stride_bytes" $

对 `Tile` 和 `Acc` 二维内存视图 (`elem_bytes` 对 Tile 为 1, 对 Acc 为 4), 正常坐标映射 (`tf = 0`) 的元素字节地址定义为:

$
  op("addr")(i,j) = "eff_addr" + i dot "stride_bytes" + j dot "elem_bytes"
$

`MD` 的 `tf` 字段 (`0 = normal`, `1 = transpose`) 仅对块 `Tile` 访存 (`tload` / `tstore`) 合法; `Acc` 访存、`Vec32` 访存以及 `gather` 访存使用 `tf != 0` 的描述符时触发 `CFG_USAGE_ERR`.

下图给出配置槽的整字位段布局. `MC` 与 `VC` 按 32-bit 零扩展字表示, `MD` 按 64-bit 字 (两个 32-bit 字) 表示.

#rivet-c-figure(mc-schema, caption: [MC 2D 形状配置槽位段 (32-bit 字视图)])

#rivet-c-figure(vc-schema, caption: [VC 1D 长度配置槽位段 (32-bit 字视图)])

#rivet-tm-figure(
  (md-0-schema, md-1-schema),
  caption: [MD 访存描述符位段 (64-bit 字视图)],
)

=== 硬件线程与执行

一个 Tile NPU 硬件线程 (hart) 由 RV64IM 标量前端和 NPU 数据通路组成. 两者共享同一套架构状态: 五个数据域的数据寄存器, 共享配置寄存器 `MC`/`VC`/`MD`, 绑定表以及程序计数器 `pc`. 本手册只定义单 hart 模型.

标量前端负责取指, 分支和标量计算; NPU 指令访问数据寄存器, 配置和内存. 指令定长 32-bit, 按 `pc` 从内存取指; `q[1:0] = 11` 按 RISC-V 规范执行, 其余按本手册执行.

除非另有说明, 指令的架构效果按程序序对后续指令可见. 实现可以并行或重排执行, 但必须保持架构效果等价. 标量与 NPU 之间的访存顺序见 @memory-model. `fence.mem`, `fence.sa`, `fence.all` 提供显式完成边界, `kernel.end` 报告 kernel 完成并隐含 `fence.all` (见 @scalar-sync). 浮点运算遵循各指令定义.

=== 内存模型 <memory-model>

内存按字节寻址, 采用小端序, 地址为 64-bit (NPU 物理有效地址范围为平台定义的 u48 字节地址). 标量访存按 RISC-V 规范执行, 要求自然对齐. NPU 访存按有效基址 `eff_addr` 与绑定 `MD` 描述符的坐标映射逐元素计算地址; 元素地址按元素字节宽自然对齐 (`Tile` 1 字节对齐, `Acc`/`Vec32` 4 字节对齐), 访存范围恰好覆盖有效区域.

NPU 访存异步完成. 同一后端的 NPU load 和 store 的读写结果须与按程序序执行一致. 标量 store 写入的字节对程序序在后的 NPU load (含 gather) 可见.

若 NPU load (含 gather) 后接标量 store, 或 NPU store 后接标量 load 或 store, 且访问的字节重叠, 软件须在两者之间执行 `fence.mem` 或 `fence.all` 才能保证程序序.

=== 异常模型与主机交互 <exception-model>

Tile NPU 不支持核内异常恢复. 任意异常发生时, 硬件在 `ERR_FLAGS` 中置位对应标志并进入 `FAULT` 状态停机, 由主机读取状态后重置并启动下一任务.

==== 主机可见控制与状态寄存器

主机通过平台 MMIO 或顶层控制接口访问以下寄存器:

#manual-table(
  columns: (1.0fr, 0.5fr, 0.6fr, 3.6fr),
  caption: [主机可见控制与异常状态寄存器],
)[
  | 寄存器       | 位宽  | 权限     | 语义                                                                                               |
  | ------------ | :---: | :------: | -------------------------------------------------------------------------------------------------- |
  | `CTRL`       | 32b   | Host W   | 写 `START` 启动 kernel (清零异常与可写配置槽、重置绑定表为 `0`、`c0..c3` 置无效); 写 `RESET` 复位  |
  | `ENTRY_PC`   | 64b   | Host RW  | kernel 入口地址 (须 4 字节对齐)                                                                    |
  | `STATUS`     | 32b   | Host R   | `[1:0]` 为运行态: `00 = IDLE`, `01 = RUNNING`, `10 = DONE`, `11 = FAULT`                           |
  | `ERR_FLAGS`  | 32b   | Host R   | 32-bit 异常位图, 各位置 1 后保持至下次 `START` 或 `RESET`; 非零时进入 `FAULT`                      |
  | `ERR_PC`     | 64b   | Host R   | 首个同步异常指令的 PC; 无同步异常时为 0                                                            |
  | `ERR_ADDR`   | 64b   | Host R   | 首个访存异常对应的有效地址; 非访存异常时为 0                                                       |
]

==== `ERR_FLAGS` 异常位图

#rivet-flags-figure(err-flags-schema, caption: [ERR_FLAGS 32-bit 异常状态位图])

#manual-table(
  columns: (0.4fr, 1.5fr, 0.9fr, 3.2fr),
  caption: [ERR_FLAGS 异常位定义],
)[
  | Bit       | 名称                   | 检测阶段  | 触发条件                                                                                                                                                                                                                 |
  | :-------: | ---------------------- | --------- | ------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------ |
  | `0`       | `INST_MISALIGN`        | 标量前端  | 取指、分支或跳转目标 PC 非 4 字节对齐                                                                                                                                                                                    |
  | `1`       | `INST_FAULT`           | 标量前端  | 取指总线访问错误                                                                                                                                                                                                         |
  | `2`       | `ILLEGAL_INST`         | 标量前端  | 未分配编码、非零保留位、越界寄存器或配置槽编号 (`a16..31`, `c4..31`, `mc/vc/md 8..31`, `bind` 越界)                                                                                                                      |
  | `3`       | `SCALAR_MEM_MISALIGN`  | 标量前端  | RV64IM 标量 load/store 地址未自然对齐                                                                                                                                                                                    |
  | `4`       | `SCALAR_MEM_FAULT`     | 标量前端  | RV64IM 标量 load/store 总线访问错误                                                                                                                                                                                      |
  | `5`       | `CFG_VALUE_ERR`        | 标量前端  | 写配置槽 `1..7` 的字段值非法 (`rows`/`cols`/`len` 不在 $[1, 32]$、`md.setx` 超出 s32、`setw` 保留位非 0)                                                                                                                 |
  | `6`       | `CFG_USAGE_ERR`        | 标量前端  | NPU 指令运行前校验失败: 未配置形状槽、形状不匹配、`md.tf != 0` 用于非块 Tile 访存、gather 索引长度不足、`mma.nt.acc`/`vmma.nt.acc`/`adrain`/`vdrain` 读取未初始化 `cS`、`vdrain` 源 `rows(cS) != 1`、行或 lane 索引越界  |
  | `7`       | `NPU_MEM_MISALIGN`     | 标量/DMA  | NPU 访存元素地址未自然对齐 (`Acc`/`Vec32` 非 4 字节对齐)                                                                                                                                                                 |
  | `8`       | `NPU_MEM_FAULT`        | 标量/DMA  | NPU 访存地址超出 u48 / 平台范围, 或外部内存总线访问错误                                                                                                                                                                  |
  | `9`       | `MXU_ERR`              | 矩阵单元  | 矩阵单元执行错误                                                                                                                                                                                                         |
  | `10`      | `ECALL_STOP`           | 标量前端  | 执行 RV64IM `ecall`                                                                                                                                                                                                      |
  | `11`      | `EBREAK_STOP`          | 标量前端  | 执行 RV64IM `ebreak`                                                                                                                                                                                                     |
  | `12..31`  | `reserved`             | —         | 固定为 0                                                                                                                                                                                                                 |
]

==== 停机与主机交互流程

+ *启动*: 主机在 `IDLE`、`DONE` 或 `FAULT` 态下设置 `ENTRY_PC` 并向 `CTRL` 写入 `START`. 硬件清零 `ERR_FLAGS`、`ERR_PC`、`ERR_ADDR` 及可写配置槽 `1..7`, 将绑定表置为 `(0, 0)`, 将 `c0..c3` 置为 `valid = 0`, 随后进入 `RUNNING` 态从 `ENTRY_PC` 取指执行.
+ *正常完成*: 执行 `kernel.end` (隐含 `fence.all`) 等待全部后端工作完成后进入 `DONE` 态并通知主机.
+ *同步异常 (bit 0..7, 10..11)*: 在标量写回级判定. 出错指令不提交, 冲刷后续指令; 硬件置位 `ERR_FLAGS` 对应位并锁存 `ERR_PC` (访存异常同时锁存 `ERR_ADDR`), 停止取指, 待此前已发出的总线事务排空后进入 `FAULT` 态并通知主机.
+ *异步异常 (bit 8..9)*: 后端上报错误时立即置位 `ERR_FLAGS` 对应位; 前端停止取指与提交新命令, 待其余总线事务排空后进入 `FAULT` 态并通知主机. 异步异常为非精确异常, 并发错误均按位保留在 `ERR_FLAGS` 中.
+ *主机处理*: 主机检测到 `STATUS == FAULT` 后读取 `ERR_FLAGS`、`ERR_PC` 和 `ERR_ADDR` 定位故障, 随后通过 `RESET` 或下一次 `START` 重启.

== 指令分类 <classification>

ISA 按五个数据域及其数据流划分功能. 下表列出正文定义的主要指令族.

#manual-table(
  columns: (1.4fr, 1.5fr, 2fr, 3fr),
  caption: [功能族总览],
)[
  | 功能族        | 主要数据流                                              | 架构职责                                         | 助记符入口                                                                                                         |
  | ------------- | ------------------------------------------------------- | ------------------------------------------------ | ------------------------------------------------------------------------------------------------------------------ |
  | 标量与控制    | Scalar ↔ Scalar #linebreak() Scalar ↔ 内存              | 基址, 步进, 索引, 标量计算, 控制流               | RV64IM (见 RISC-V 规范)                                                                                            |
  | 配置与绑定    | Scalar → MC, VC, MD #linebreak() 槽号 → 绑定表          | 设置共享 shape 与访存步长, 绑定数据寄存器到槽位  | `{mc,vc,md}.seti`, `{mc,vc,md}.setx` #linebreak() `{mc,vc,md}.copy`, `{mc,md}.setw` #linebreak() `bind.{cfg,mem}`  |
  | 地址与访存    | 内存 ↔ `t/a/v`                                          | 由标量基址与绑定 `MD` 执行整块与 gather 访存     | `{t,a,v}{load,store}` #linebreak() `{t,v}load.gather`                                                              |
  | 初始化与搬运  | 域内 #linebreak() `a` ↔ `v` #linebreak() Scalar ↔ lane  | 填充, 复制, 行搬运, lane 搬运和广播              | `{t,a,v}{fill,fillx,copy}` #linebreak() `a{insert,extract}.row` #linebreak() `v{insert,broadcast}`                 |
  | 矩阵乘与流出  | `t` × `t` → `c` #linebreak() `c` → `a/v`                | `i8` 矩阵乘/点积 (`i32` 累加) 与反量化流出       | `mma`, `vmma` #linebreak() `adrain`, `vdrain`                                                                      |
  | 逐元素与广播  | `a/v` 同域 #linebreak() Acc ↔ Vec32 广播                | 算术, 位运算, 移位, 特殊函数, 比较和选择         | `{a,v}op` #linebreak() `.byrow`, `.bycol` #linebreak() `cmp`, `select`, `mask`                                     |
  | 规约          | `a` → `v` #linebreak() `v` → `v`                        | 行规约, 向量规约, 平方和和 argmax                | `areduce` #linebreak() `vreduce`                                                                                   |
  | 量化与反量化  | `a` ↔ `t`                                               | Acc 与 Tile 之间的按行量化/反量化                | `aquant.rows.q8s32` #linebreak() `tdequant.rows.f32`                                                               |
  | 同步与结束    | 后端 → 完成边界 #linebreak() kernel → 完成              | 访存, 矩阵单元, 全后端完成以及 kernel 生命周期   | `fence.mem`, `fence.sa`, `fence.all` #linebreak() `kernel.end`                                                     |
]

== 指令空间组织 <instruction-space>

所有指令 (标量与非标量) 均为定长 32-bit. 指令空间按指令字最低两位划分:

指令字的最低两位记为 `q`, 沿用 RISC-V 的 quadrant 命名. `q = 11` 用于 RV64IM 标量指令, 即 64-bit 基础整数指令集与乘除扩展.

`q = 00`、`01` 和 `10` 在本 ISA 中用于非标量指令. `00` 用于逐元素计算, `01` 用于访存与搬运, `10` 用于跨域计算与控制. 各空间的指令族见下表.

#manual-table(
  columns: (0.5fr, 1fr, 3fr),
  caption: [非标量指令空间分配],
)[
  | `[1:0]`  | 功能域          | 内容                                                                                               |
  | :------: | --------------- | -------------------------------------------------------------------------------------------------- |
  | `00`     | 通用逐元素计算  | 算术, 位运算, 移位, 比较, Scalar 变体 (`opx`, `cmpx`), 向量广播, 融合乘加, select, mask, 特殊函数  |
  | `01`     | 数据传输与重排  | 矩阵/向量访存, gather, fill, copy, 行和 lane 搬运, 转置                                            |
  | `10`     | 跨域计算与控制  | 矩阵乘与点积, 累加器流出, 规约, Acc↔Tile 量化/反量化, 配置与绑定, 同步, `kernel.end`; 其余预留     |
]

#note[
  `10` 空间中尚未分配的编码保留用于扩展. 当前分配见 @major-opcodes.
]

== 指令格式 <encoding>

标量指令格式见 RISC-V 规范. 本节定义非标量指令格式.

所有非标量指令定长 32-bit. 指令字最低两位 `[1:0]` 为类别标签 (见 @instruction-space); `[31:28]` 为主操作码 `major4`, 中间的选择子与操作数字段按 `major4` 解释.

=== 格式分类

所有格式均以 `major4[31:28]` 开头, 以 `q[1:0]` 结尾. 下表仅列出中间字段 `[27:2]` 及其主要用途; 各指令族的完整分配见后文的 `major4` 分配表.

#manual-table(
  columns: (0.6fr, 3fr, 3.2fr),
  caption: [非标量指令格式],
)[
  | 格式  | 中间字段 `[27:2]`                    | 主要用途                                                             |
  | :---: | ------------------------------------ | -------------------------------------------------------------------- |
  | R4    | `sel3 + funct3 + aux5 + 3 × field5`  | gather; 行/lane 搬运; 矩阵乘与流出; 量化; 配置/绑定; 比较/选择/掩码  |
  | R3    | `sel3 + funct4 + aux4 + 3 × field5`  | 二元逐元素计算; 矩阵与向量广播 (`aux4 = {rsv2, dt2}`)                |
  | R2    | `sel3 + funct3 + aux10 + S5 + D5`    | 整块访存 (`simm10`); 单源搬运; 规约; 一元计算 (`dt2`)                |
  | I     | `sel2 + funct3 + imm16 + D5/slot5`   | 立即数填充与配置槽写入                                               |
  | Z     | `funct3 + reserved23`                | 同步与 kernel 结束                                                   |
]

=== 位段布局

#rivet-format-figure(fmt-r4-schema, caption: [R4 格式: 四个 5-bit 槽位])

#rivet-format-figure(fmt-r3-schema, caption: [R3 格式: 三个 5-bit 槽位与 aux4])

#rivet-format-figure(fmt-r2-schema, caption: [R2 格式: 两个 5-bit 槽位与 aux10])

#rivet-format-figure(fmt-i-schema, caption: [I 格式: 16-bit 立即数])

#rivet-format-figure(fmt-z-schema, caption: [Z 格式: 无显式操作数])

=== 选择子与简写

`sel2`/`sel3` 为 2-bit/3-bit 选择子, 具体含义由 `major4` 解释; 承载数据域编码时语义值记为 `dom2`. `funct3`/`funct4` 为操作选择. 各选择子位的语义:

#manual-table(
  columns: (1fr, 5.6fr),
  caption: [选择子位语义],
)[
  | 简写      | 含义                                                                                           |
  | --------- | ---------------------------------------------------------------------------------------------- |
  | `dom2`    | 架构数据域选择: `00/01/11` 依次表示 Tile/Acc/Vec32; `10` 保留                                  |
  | `dt2`     | 元素类型选择 (固定位于 `[18:17]`): `00 = f32` (默认可省略), `01 = i32`, `10 = u32`, `11` 保留  |
  | `BX`      | 第二源选择 (`B`/`xS` 二选一): `0` 选择同域寄存器 `B`, `1` 选择 Scalar 寄存器 `xS`              |
  | `FS`      | fill 来源选择: `0` 选择立即数 `fill5`, `1` 选择 Scalar 寄存器 `xFill`                          |
  | `IS`      | 索引来源选择: `0` 选择 `index5` 中的立即数, `1` 选择由 `index5` 指定的 Scalar 寄存器           |
  | `LS`      | load/store 选择: `0` 表示 load, `1` 表示 store                                                 |
  | `DIR`     | 广播方向: `0` 表示按行, `1` 表示按列                                                           |
  | `MV`      | `DRAIN` 输出域选择 (`[27]`): `0` 表示 `adrain` (Acc), `1` 表示 `vdrain` (Vec32)                |
  | `TF`      | `md.setx` 转置标志 (`[25]`): `0` 表示 `normal`, `1` 表示 `transpose`                           |
  | `BM`      | `CFG_BIND` 目标选择 (`[25]`): `0` 绑定形状 (`MC`/`VC`), `1` 绑定访存 (`MD`)                    |
  | `fmt3`    | `MMA` 输入格式 (`[27:25]`): `000 = i8`, 其余保留                                               |
  | `G`       | 操作组; 与 `op3` 共同组成 `funct4`, 选择逐元素操作                                             |
  | `xBound`  | Scalar 边界操作数: 按指令解释为 `xBounds`, `xLen` 或 `xDelta`                                  |
  | `index5`  | 5-bit 索引字段: 由 `IS` 选择立即数索引或 Scalar 寄存器索引                                     |
  | `vVal5`   | `areduce.rows.argmax` 和 `vreduce.argmax` 的值目的寄存器字段                                   |
]

字段名后的数字表示位宽, 如 `D5`, `dom2`, `dt2`, `cS3`, `simm10`.

=== `major4` 分配 <major-opcodes>

各功能域的指令族编码分配如下; 未列出的码点均为预留:

#manual-table(
  columns: (1fr, 1fr, 2.2fr, 1.2fr),
  caption: [major4 指令族分配],
)[
  | 功能域  | `major4`  | 指令族           | 格式   |
  | ------- | --------- | ---------------- | ------ |
  | `00`    | `0000`    | `E_BIN`          | R3     |
  | `00`    | `0001`    | `E_UNARY`        | R2     |
  | `00`    | `0010`    | `E_CMP`          | R4     |
  | `00`    | `0011`    | `E_R4`           | R4     |
  | `00`    | `0100`    | `E_MASK`         | R4     |
  | `00`    | `0101`    | `E_BCAST`        | R3     |
  | `01`    | `0000`    | `M_BLK`          | R2/R4  |
  | `01`    | `0001`    | `FILL_IMM`       | I      |
  | `01`    | `0010`    | `REG_MOVE`       | R2     |
  | `01`    | `0011`    | `ROW_LANE_MOVE`  | R4     |
  | `10`    | `0000`    | `MMA`            | R4     |
  | `10`    | `0001`    | `AREDUCE`        | R2/R4  |
  | `10`    | `0010`    | `VREDUCE`        | R2/R4  |
  | `10`    | `0011`    | `DRAIN`          | R4     |
  | `10`    | `0100`    | `QNT`            | R4     |
  | `10`    | `0101`    | `CFG_SETI`       | I      |
  | `10`    | `0110`    | `CFG_REG`        | R4     |
  | `10`    | `0111`    | `CFG_BIND`       | R4     |
  | `10`    | `1000`    | `SYS`            | Z      |
]

编码原则:

+ `reserved` 字段必须为 0, 非零组合为保留编码;
+ 操作数字段中的寄存器编号合法范围按域决定: Tile/Vec32/Scalar 为 `0..31`, Acc 为 `0..15`, MatAcc (`c`) 为 `0..3` (`4..7` 预留), 配置槽 `MC`/`VC`/`MD` 为 `0..7`; 超出合法范围的编码为保留编码;
+ 译码按 `q` → `major4` → `funct3`/`funct4` → `sel3` 分层: 操作数字段位置全局固定 (`D5` 在 `[6:2]`, 第一源/`xBase` 在 `[11:7]`, 第二源/索引/`vIdx`/`vCol`/`N5` 在 `[16:12]`), 寄存器读取可在译码完成前开始;
+ `E_BIN`、`E_BCAST`、`E_UNARY`、`E_CMP` 的元素类型字段 `dt2` 全局固定在 `[18:17]`, `00` 表示 `f32`;
+ `sel3` 内高位优先放域选择 (`dom2`) 或配置池选择 (`sel2`), 变体位 (`BX`, `FS`, `IS`, `DIR`, `TF`, `BM`) 固定占 `[25]`.

= 标量与同步 <scalar-sync>

标量指令集采用 RV64IM: 标量算术, 逻辑, 比较, 分支, 跳转和标量访存均按 RISC-V 规范执行, 不在本手册定义. 本章只定义 NPU 特有的同步指令.

#instruction-table(caption: [同步指令])[
  | Instruction   | Format  | Operation                                | Summary                            |
  | :-----------: | :-----: | ---------------------------------------- | ---------------------------------- |
  | `fence.mem`   | Z       | 等待此前所有内存读完成、所有内存写可见.  | 后续标量和 NPU 访存均须等待.       |
  | `fence.sa`    | Z       | 等待此前矩阵单元 (`MMA`/`DRAIN`) 完成.   | 后续矩阵单元操作与结果读取须等待.  |
  | `fence.all`   | Z       | 等待此前全部后端工作完成.                | 后续访存及后端操作均须等待.        |
  | `kernel.end`  | Z       | 报告 kernel 完成并进入 `DONE` 态.        | 隐含 `fence.all`.                  |
]

#example[
  设 `mc1` 配置为 $1 times 1$ (`t0` 绑定 `mc1` 与 `md0`), `x1` 为内存地址, 该处字节为 `0x11`, `x2` 的值为 `0x22`.

  ```asm
  tload t0, 0(x1)
  fence.mem
  sb    x2, 0(x1)
  ```

  `t0` 的首元素读到 `0x11`, 随后 `sb` 将该字节写为 `0x22`. 若第一条改为 `tstore t0, 0(x1)` 且 `t0` 的首元素为 `0x33`, `sb` 仍在 `tstore` 完成后写入, 该字节最终为 `0x22`.
]

同步与 kernel 结束指令使用 Z 格式, 无显式操作数:

#rivet-encoding-figure(sys-schema, caption: [同步与结束格式 (SYS)])

= 配置与绑定指令 <configuration>

共享配置池包含 `MC` (`mc0..mc7`)、`VC` (`vc0..vc7`) 和 `MD` (`md0..md7`). 本章定义配置槽的写入与复制指令, 以及数据寄存器到配置槽的绑定指令.

`mc0`、`vc0` 和 `md0` 为只读默认槽. 保留编码 (如槽号越界或非零保留位) 在译码阶段触发 `ILLEGAL_INST`; 合法编码且目的为 `0` 号槽的写指令作为空操作忽略, 不修改状态也不校验写入值.

#instruction-table(
  columns: (1.5fr, 0.45fr, 2.2fr, 1.9fr),
  caption: [配置与绑定指令],
)[
  | Instruction        | Format  | Operation                            | Summary                                    |
  | :----------------- | :-----: | ------------------------------------ | ------------------------------------------ |
  | `mc.seti`          | I       | `mc[K] = (imm16[5:0], imm16[11:6])`  | 立即数设置 2D 形状槽 `mcK`.                |
  | `vc.seti`          | I       | `vc[K] = imm16[5:0]`                 | 立即数设置 1D 长度槽 `vcK`.                |
  | `md.seti{.t}`      | I       | `md[K] = (sext(imm16), tf)`          | 立即数设置访存描述符 `mdK` (`.t` 置转置).  |
  | `mc.setx`          | R4      | `mc[K] = (x[xRows], x[xCols])`       | 从两个 Scalar 设置 `mcK` 行列数.           |
  | `vc.setx`          | R4      | `vc[K] = x[xLen]`                    | 从 Scalar 设置 `vcK` 长度.                 |
  | `md.setx{.t}`      | R4      | `md[K] = (x[xStride][31:0], tf)`     | 从 Scalar 设置 `mdK` 步长 (`.t` 置转置).   |
  | `{mc,vc,md}.copy`  | R4      | `cfgD = cfgS`                        | 同池复制单个配置槽.                        |
  | `{mc,md}.setw`     | R4      | `cfgD = unpack(x[xS])`               | 整字写入 `mcK` 或 `mdK`.                   |
  | `bind.cfg`         | R4      | `cfg_id[D..D+N] = K`                 | 将连续数据寄存器绑定到 `mcK` / `vcK`.      |
  | `bind.mem`         | R4      | `md_id[D..D+N] = K`                  | 将连续数据寄存器绑定到 `mdK`.              |
]

`CFG_SETI` 使用 I 格式 (`major4 = 0101`), `CFG_REG` (`major4 = 0110`) 与 `CFG_BIND` (`major4 = 0111`) 使用 R4 格式:

#rivet-encoding-figure(cfg-seti-schema, caption: [立即数写配置槽格式 (CFG_SETI, I)])

#rivet-encoding-figure(cfg-reg-schema, caption: [写入与复制配置槽格式 (CFG_REG, R4)])

#rivet-encoding-figure(cfg-bind-schema, caption: [配置绑定格式 (CFG_BIND, R4)])

== 立即数配置 (`CFG_SETI`) <cfg-seti>

```asm
mc.seti    mcK, rows, cols
vc.seti    vcK, len
md.seti    mdK, stride
md.seti.t  mdK, stride
```

`mc.seti` 将 `rows` (`[5:0]`) 与 `cols` (`[11:6]`) 打包进 `imm16` (`imm16[15:12]` 须为 0, 非零为保留编码); `vc.seti` 将 `len` (`[5:0]`) 放入 `imm16` (`imm16[15:6]` 须为 0, 非零为保留编码). 写入槽 `1..7` 时, `rows`、`cols`、`len` 须在 $[1, 32]$ 内, 否则触发 `CFG_VALUE_ERR`.

`md.seti` 与 `md.seti.t` 将 `imm16` 符号扩展到 32-bit 写入 `stride_bytes`, 同时分别将 `tf` 置 `0` (`funct3 = 000`) 或 `1` (`funct3 = 001`).

== 配置槽写入与复制 (`CFG_REG`) <cfg-reg>

```asm
mc.setx          mcK, xRows, xCols
vc.setx          vcK, xLen
md.setx          mdK, xStride
md.setx.t        mdK, xStride
{mc,vc,md}.copy  cfgD, cfgS
{mc,md}.setw     cfgD, xS
```

- `mc.setx` / `vc.setx`: 校验 `x[xRows]`、`x[xCols]`、`x[xLen]` 须在 $[1, 32]$ 内 (完整 64-bit 值校验), 越界触发 `CFG_VALUE_ERR`.
- `md.setx` / `md.setx.t`: 校验 `x[xStride]` 可由有符号 32-bit 表示 (bit 63:31 全 0 或全 1), 否则触发 `CFG_VALUE_ERR`; 通过后写入低 32 bit 并将 `tf` 置 `0` 或 `1`.
- `{mc,md}.setw` 按 @overview 的配置槽位段图解释 `x[xS]` 并写入 `cfgD`. `mc.setw` 要求 `x[xS][63:12] == 0`, 且 `rows`、`cols` 均在 $[1, 32]$ 内. `md.setw` 要求 `x[xS][63:33] == 0`. 校验失败时触发 `CFG_VALUE_ERR`.
- `{mc,vc,md}.copy` 将同池源槽 `cfgS` 的全部字段复制到 `cfgD`.

`funct3 = 010` 选择 `{mc,md}.setw`. `funct3 = 011..111` 保留.

== 寄存器绑定 (`CFG_BIND`) <cfg-bind>

```asm
bind.cfg      {t,a}D, mcK[, N]
bind.cfg      vD,     vcK[, N]
bind.mem      {t,a,v}D, mdK[, N]
```

`bind.cfg` 与 `bind.mem` 将从 `D` 开始、相对偏移 `0..N` 的连续数据寄存器 `D .. D + N` 绑定到共享槽 `K` ($0 <= K <= 7$); 省略 `N` 时默认为 `0` (仅绑定单个寄存器 `D`). 若 `D + N` 超出该数据域寄存器上限, 视为保留编码 (`ILLEGAL_INST`).

`funct3 = 001..111` 保留.

#example[
  配置一块 $16 times 32$ 的行主序矩阵视图 (步长存放在 `xStride`), 并将 `t0..t3` 绑定到该视图:

  ```asm
  mc.seti   mc1, 16, 32
  md.setx   md1, xStride
  bind.cfg  t0, mc1, 3      # t0..t3 -> mc1 (16x32)
  bind.mem  t0, md1, 3      # t0..t3 -> md1 (stride = xStride)
  ```
]

= 地址与访存指令 <memory>

NPU 访存指令由标量寄存器 `xBase` 提供内存基址, 结合数据寄存器绑定的 `MC`/`VC` (有效区域) 和 `MD` (步长与转置) 执行访存. 访存指令不修改 `xBase` 与绑定描述符. 标量访存由 RV64IM 指令执行, 两者之间的内存序见 @memory-model.

#instruction-table(
  columns: (1.5fr, 0.5fr, 2.5fr, 2.1fr),
  caption: [地址与访存指令],
)[
  | Instruction     | Format  | Operation                    | Summary                                                  |
  | :-------------- | :-----: | ---------------------------- | -------------------------------------------------------- |
  | `{t,a}load`     | R2      | D[i,j] = memory[addr(i,j)]   | 以 `xBase + offset` 与绑定 `MD` 加载 Tile/Acc 有效区域.  |
  | `{t,a}store`    | R2      | memory[addr(i,j)] = S[i,j]   | 将 Tile/Acc 有效区域写回内存.                            |
  | `vload`         | R2      | D[j] = memory[addr(j)]       | 以 `xBase + offset` 与绑定 `MD` 加载 Vec32 有效区域.     |
  | `vstore`        | R2      | memory[addr(j)] = S[j]       | 将 Vec32 有效区域写回内存.                               |
  | `tload.gather`  | R4      | D[i,j] = memory[gaddr(i,j)]  | 以 Vec32 索引向量 gather 加载到 Tile 行.                 |
  | `vload.gather`  | R4      | D[j] = memory[gaddr(j)]      | 以 Vec32 索引向量 gather 加载到 Vec32.                   |
]

`M_BLK` 的 `funct3 = {FORM, LS}`: `FORM[24:23]` 区分整块访问 (`00`) 与 gather (`01`), 最低位 `LS` 选择 load (`0`) 或 store (`1`). 两种形式均将 `xBase` 固定在 `[11:7]`, 将数据寄存器 `D/S` 固定在 `[6:2]`:

#rivet-encoding-figure(m-blk-schema, caption: [整块与向量访存格式 (M_BLK, R2)])

#rivet-encoding-figure(
  m-gather-schema,
  caption: [Gather 访存格式 (M_BLK gather, R4)],
)

== 基础访存指令

=== 矩阵与向量整块访存 <mem-block>

```asm
tload   tD, offset(xBase)
tstore  tS, offset(xBase)

aload   aD, offset(xBase)
astore  aS, offset(xBase)

vload   vD, offset(xBase)
vstore  vS, offset(xBase)
```

整块访存的有效基址定义为:

$ "eff_addr" = x["xBase"] + ("sign_ext"("simm10") << "shift") $

其中 `simm10` 为指令 `[21:12]` 的 10-bit 有符号整数 ($[-512, 511]$), 移位量 `shift` 按数据域的默认连续步长缩放:

#manual-table(
  columns: (0.8fr, 0.6fr, 1.35fr, 1.7fr, 1.75fr),
  caption: [整块访存按域缩放偏移规则],
)[
  | 数据域  | `dom2`  | 缩放系数            | 字节偏移范围          | 汇编示例                 |
  | ------- | :-----: | :-----------------: | --------------------- | ------------------------ |
  | Tile    | `00`    | `× 32 B` (`<< 5`)   | `[-16384, +16352]` B  | `tload t1, 1024(xW)`     |
  | Acc     | `01`    | `× 128 B` (`<< 7`)  | `[-65536, +65408]` B  | `astore a0, 4096(xOut)`  |
  | Vec32   | `11`    | `× 4 B` (`<< 2`)    | `[-2048, +2044]` B    | `vload v1, 128(xS)`      |
]

汇编语法直接书写字节偏移量 `offset` (为 `0` 时可写作 `0(xBase)` 或 `(xBase)`), 汇编器校验对齐后编码为 `simm10 = offset >> shift`.

矩阵整块 load 遍历目的寄存器 `D` 的有效元素 (`rows(D) × cols(D)`), store 遍历源寄存器 `S` 的有效元素:

```text
load:
    for 0 <= i < rows(D):
        for 0 <= j < cols(D):
            D[i,j] ← memory[addr(i,j)]

store:
    for 0 <= i < rows(S):
        for 0 <= j < cols(S):
            memory[addr(i,j)] ← S[i,j]
```

向量整块 load/store 遍历有效 lane:

```text
load:
    for 0 <= j < len(D):
        D[j] ← memory[addr(j)]

store:
    for 0 <= j < len(S):
        memory[addr(j)] ← S[j]
```

`Acc` 和 `Vec32` 访存要求绑定的 `MD.tf == 0`, 否则触发 `CFG_USAGE_ERR`; 每个元素地址须按元素宽自然对齐 (`Acc`/`Vec32` 4 字节对齐), 否则触发 `NPU_MEM_MISALIGN`.

==== 转置 <transpose>

绑定 `MD` 的 `tf = 1` 仅对块 `Tile` 访存 (`tload` / `tstore`) 合法, 交换访存坐标:

```text
load:  tD[i,j] ← memory[addr(j,i)]
store: memory[addr(j,i)] ← tS[i,j]
```

转置访问在内存中覆盖 `cols(t)` 行, 每行连续访问 `rows(t)` 字节.

=== Gather 加载 <mem-gather>

```asm
tload.gather   tD, (xBase), vIdx
vload.gather   vD, (xBase), vIdx
```

`vIdx` 为 `Vec32` 索引向量, 其每个有效 lane 均按无符号 32-bit (`u32`) 解释; 绑定 `MD` 的 `stride_bytes` 为有符号 32-bit, 且要求 `MD.tf == 0`, 否则触发 `CFG_USAGE_ERR`.

gather 要求索引向量的有效长度不得少于本次访存所需条目数, 否则触发 `CFG_USAGE_ERR`:

- `tload.gather`: 要求 $op("len")("vIdx") >= op("rows")("tD")$.
- `vload.gather`: 要求 $op("len")("vIdx") >= op("len")("vD")$.

`tload.gather` 的元素地址和执行定义为:

$
  op("gaddr")(i,j) = x["xBase"] + "vIdx"[i] dot "stride_bytes" + j
$

```text
for 0 <= i < rows(tD):
    for 0 <= j < cols(tD):
        tD[i,j] ← memory[gaddr(i,j)]
```

`vload.gather` 的元素地址和执行定义为:

$ op("gaddr")(j) = x["xBase"] + "vIdx"[j] dot "stride_bytes" $

```text
for 0 <= j < len(vD):
    vD[j] ← memory[gaddr(j)]
```

== 示例

=== Embedding 查表

`v1` 保存一组 `u32` token ID (默认 `vc0`, `len = 32`), `xEmb` 与 `xScl` 分别指向 embedding 表与表 scale 基址. 两条 gather 共用同一索引向量:

```asm
vload        v1, 0(xIds)           # md0: stride = 4B, 连续加载 32 个 token ID
tload.gather t0, (xEmb), v1        # md1: stride = hidden_dim
vload.gather v2, (xScl), v1        # md0: stride = 4B
```

= 填充与搬运 <data-movement>

本章定义数据寄存器的填充、复制、行搬运、lane 搬运和广播操作. 除 `fill` 立即数编码需区分浮点与整数解释外, 本章其余指令均为纯位宽级数据搬运, 只校验有效形状匹配.

#instruction-table(caption: [填充与搬运指令])[
  | Instruction      | Format  | Operation                | Summary                                                  |
  | :--------------: | :-----: | ------------------------ | -------------------------------------------------------- |
  | `{a,v}fill`      | I       | D[p] = bf16_to_f32(imm)  | 将 BF16 立即数扩展为 `f32` 填入 Acc/Vec32 有效区域.      |
  | `tfill`          | I       | D[p] = imm[7:0]          | 将 8-bit 整数立即数填入 Tile 有效区域.                   |
  | `{a,v}fill.i32`  | I       | D[p] = sext(imm)         | 将 16-bit 有符号立即数符号扩展为 32-bit 填入 Acc/Vec32.  |
  | `{t,a,v}fillx`   | R2      | D[p] = xS                | 用 Scalar 低 8b/32b 原始位模式填充有效区域.              |
  | `{t,a,v}copy`    | R2      | D[p] = S[p]              | 复制同域 Tile/Acc/Vec32 的有效数据.                      |
  | `ainsert.row`    | R4      | D[rd,j] = S[j]           | 将 Vec32 写入 Acc 的指定行.                              |
  | `aextract.row`   | R4      | D[j] = S[rs,j]           | 从 Acc 指定行提取到 Vec32.                               |
  | `vinsert`        | R4      | D[lane] = xS             | 将 Scalar 低 32b 写入 Vec32 的指定 lane.                 |
  | `vbroadcast`     | R4      | D[j] = S[lane]           | 将源 Vec32 的一个 lane 广播到目的有效区域.               |
]

`fill` 单独占用 `major4 = FILL_IMM`, 使用 I 格式, 由 `funct3[25:23]` 区分浮点 (`000`) 与整数 (`001`) 立即数解释:

#rivet-encoding-figure(fill-imm-schema, caption: [fill 格式 (FILL_IMM, I)])

`fillx`/`copy` 占用 `major4 = REG_MOVE`, 使用 R2 格式:

#rivet-encoding-figure(
  reg-move-schema,
  caption: [fillx/copy 格式 (REG_MOVE, R2)],
)

行搬运与 lane 操作共用 `ROW_LANE_MOVE` 的 R4 格式; `[27:26]` 保留为 0; `IS` 选择索引来源:

#rivet-encoding-figure(
  row-lane-move-schema,
  caption: [行搬运与 lane 操作格式 (ROW_LANE_MOVE)],
)

#manual-table(
  columns: (0.6fr, 2.3fr, 0.8fr, 0.8fr, 1fr),
  caption: [ROW_LANE_MOVE 的操作],
)[
  | `funct3`  | 指令                       | D5     | S5      | index5     |
  | `000`     | `ainsert.row aD[rd], vS`   | Acc    | Vec32   | 目的行     |
  | `001`     | `aextract.row vD, aS[rs]`  | Vec32  | Acc     | 源行       |
  | `011`     | `vinsert vD[lane], xS`     | Vec32  | Scalar  | 目的 lane  |
  | `100`     | `vbroadcast vD, vS[lane]`  | Vec32  | Vec32   | 源 lane    |
]

`funct3` 为 `010` 或 `101..111` 的编码均保留, 与 `IS` 取值无关. 索引越界 (`rd >= rows(aD)`、`rs >= rows(aS)`、`lane >= len(v)`) 时触发 `CFG_USAGE_ERR`.

== 填充指令 <fill-instr>

```asm
{a,v}fill      D, imm
tfill          tD, imm
{a,v}fill.i32  D, imm
{t,a,v}fillx   D, xS
```

- `{a,v}fill` (`funct3 = 000`, 仅 Acc/Vec32): `imm16` 按 BF16 位模式解释, 零扩展后左移 16 bit 得到 `f32` 位模式 (`zext(imm16) << 16`); 常用浮点常数 ($plus.minus 0, plus.minus 1, plus.minus 0.5, plus.minus infinity$ 等) 均可精确表示.
- `tfill` / `{a,v}fill.i32` (`funct3 = 001`): `imm16` 按 16-bit 二进制补码符号扩展到 32 bit, Tile 取低 8 bit, Acc/Vec32 取全部 32 bit.
- `{t,a,v}fillx`: 直接截取 `x[xS]` 的低 8 bit (Tile) 或低 32 bit (Acc/Vec32) 写入目标有效区域.

对于矩阵目标, 令 $R = op("rows")(D), C = op("cols")(D)$, 执行:

```text
for 0 <= i < R:
    for 0 <= j < C:
        D[i,j] ← value
```

对于向量目标, 令 $N = op("len")(D)$, 执行:

```text
for 0 <= j < N:
    D[j] ← value
```

== 复制指令 <copy-instr>

```asm
{t,a,v}copy D, S
```

`copy` 按位复制同域源寄存器的有效元素到目的有效区域, 要求源与目的的有效形状相同 (否则触发 `CFG_USAGE_ERR`), 目标有效区域之外的物理位置保持不变.

```text
matrix:
    for 0 <= i < rows(D):
        for 0 <= j < cols(D):
            D[i,j] ← S[i,j]

vector:
    for 0 <= j < len(D):
        D[j] ← S[j]
```

示例:

```asm
bind.cfg t1, mc1
tcopy    t1, t0
```

前一条将 `t1` 绑定到与 `t0` 相同的形状槽, 后一条按值复制 Tile 数据.

== Acc 和 Vec32 的行搬运 <row-move-acc>

```asm
ainsert.row  aD[rd], vS
aextract.row vD,     aS[rs]
```

在 Vec32 与 Acc 的指定行之间按位搬运数据, 要求 `len(v) == cols(a)` 且行号在有效行数内 (否则触发 `CFG_USAGE_ERR`).

`ainsert.row` 操作:

```text
for 0 <= j < cols(aD):
    aD[rd,j] ← vS[j]
```

只有目标 Acc 的第 `rd` 行被修改, 其他行保持原值.

`aextract.row` 操作:

```text
for 0 <= j < cols(aS):
    vD[j] ← aS[rs,j]
```

只有 `vD` 的有效 lane 被写入, 其他 lane 保持原值.

== Vec32 lane 操作 <lane-move>

```asm
vinsert    D[lane], xS
vbroadcast D, S[lane]
```

`vinsert` 将 Scalar 低 32 bit 写入 Vec32 的指定 lane, `vbroadcast` 将源 Vec32 的一个 lane 广播到目的有效区域. `lane` 可以是立即数, 也可以由 Scalar 寄存器提供; `lane` 越界触发 `CFG_USAGE_ERR`.

`vinsert` 操作:

```text
D[lane] ← x[xS][31:0]
```

`vbroadcast` 操作:

```text
for 0 <= j < len(D):
    D[j] ← S[lane]
```

= 矩阵乘、点积与累加器流出 <matrix>

本章定义 `i8` 矩阵乘、Tile 行点积以及 `MatAcc` 累加器流出指令. 矩阵乘与点积写入逻辑累加器 `MatAcc` (`c0..c3`), 累加结果为 `i32`; `adrain` / `vdrain` 将 `c0..c3` 经反量化或格式转换输出到 `Acc` 或 `Vec32`.

#instruction-table(
  columns: (1.4fr, 0.45fr, 2.5fr, 1.9fr),
  caption: [矩阵乘、点积与累加器流出指令],
)[
  | Instruction     | Format  | Operation                                                            | Summary                                            |
  | :-------------: | :-----: | -------------------------------------------------------------------- | -------------------------------------------------- |
  | `mma.nt.zero`   | R4      | $"cD"[m,n] = sum_k "tA"[m,k] times "tB"[n,k]$                        | `i8` 矩阵乘, 写入 `i32` `cD` 并锁存形状 $(M, N)$.  |
  | `mma.nt.acc`    | R4      | $"cD"[m,n] += sum_k "tA"[m,k] times "tB"[n,k]$                       | `i8` 矩阵乘, 累加到已初始化的 `cD`.                |
  | `vmma.nt.zero`  | R4      | $"cD"[0,n] = sum_k "tA"[r,k] times "tB"[n,k]$                        | Tile 行点积, 写入 `cD` 并锁存形状 $(1, N)$.        |
  | `vmma.nt.acc`   | R4      | $"cD"[0,n] += sum_k "tA"[r,k] times "tB"[n,k]$                       | Tile 行点积, 累加到已初始化的 `cD`.                |
  | `adrain`        | R4      | $"aD"[i,j] = op("f32")("cS"[i,j]) times "vRow"[i] times "vCol"[j]$   | 将 `cS` 反量化为 `f32` 写入 `Acc`.                 |
  | `adrain.add`    | R4      | $"aD"[i,j] += op("f32")("cS"[i,j]) times "vRow"[i] times "vCol"[j]$  | 将 `cS` 反量化为 `f32` 并累加到 `Acc`.             |
  | `adrain.f32`    | R4      | $"aD"[i,j] = op("f32")("cS"[i,j])$                                   | 将 `cS` 无 scale 转为 `f32` 写入 `Acc`.            |
  | `adrain.i32`    | R4      | $"aD"[i,j] = "cS"[i,j]$                                              | 将 `cS` 原始 `i32` 写入 `Acc`.                     |
  | `vdrain`        | R4      | $"vD"[j] = op("f32")("cS"[0,j]) times "xRow" times "vCol"[j]$        | 将 1 行 `cS` 反量化为 `f32` 写入 `Vec32`.          |
  | `vdrain.add`    | R4      | $"vD"[j] += op("f32")("cS"[0,j]) times "xRow" times "vCol"[j]$       | 将 1 行 `cS` 反量化为 `f32` 并累加到 `Vec32`.      |
  | `vdrain.f32`    | R4      | $"vD"[j] = op("f32")("cS"[0,j])$                                     | 将 1 行 `cS` 无 scale 转为 `f32` 写入 `Vec32`.     |
  | `vdrain.i32`    | R4      | $"vD"[j] = "cS"[0,j]$                                                | 将 1 行 `cS` 原始 `i32` 写入 `Vec32`.              |
]

== 矩阵乘与点积格式 (`MMA`)

```asm
mma.nt.zero   cD, tA, tB
mma.nt.acc    cD, tA, tB

vmma.nt.zero  cD, tA[row], tB
vmma.nt.acc   cD, tA[row], tB
```

#rivet-encoding-figure(
  mma-schema,
  caption: [矩阵乘与向量—矩阵乘格式 (MMA/VMMA)],
)

操作数含义:

#manual-table(
  columns: (0.9fr, 0.9fr, 3.5fr),
  caption: [矩阵乘与点积操作数],
)[
  | 操作数     | 数据域  | 作用                                             |
  | ---------- | ------- | ------------------------------------------------ |
  | `tA`       | Tile    | MMA 的左操作数 (`i8`), 形状 $M times K$          |
  | `tA[row]`  | Tile    | VMMA 的 Tile 行输入 (`i8`), 形状 $1 times K$     |
  | `tB`       | Tile    | MMA 或 VMMA 的右操作数 (`i8`), 形状 $N times K$  |
  | `cD`       | MatAcc  | 目的与累加逻辑寄存器 `c0..c3` (`4..7` 保留扩展)  |
]

数学形式:

#manual-table(
  columns: (1fr, 4fr),
  caption: [矩阵乘与点积的数学形式],
)[
  | 形式       | 运算                                         |
  | ---------- | -------------------------------------------- |
  | `mma.nt`   | $D_(i,j) = sum_(k=0)^(K-1) A_(i,k) B_(j,k)$  |
  | `vmma.nt`  | $D_(0,j) = sum_(k=0)^(K-1) A_k B_(j,k)$      |
]

#note[
  矩阵乘 nt 形式记作 $A_(M times K) (B_(N times K))^top -> D_(M times N)$. 脉动阵列右操作数按行装入, 因此 `tB` 以 $N times K$ 存放在 Tile 中.
]

== `mma.nt.zero` 和 `mma.nt.acc` <matrix-mma>

```asm
mma.nt.zero cD, tA, tB
mma.nt.acc  cD, tA, tB
```

要求 $op("cols")("tA") = op("cols")("tB") = K$, 否则触发 `CFG_USAGE_ERR`. 令 $M = op("rows")("tA")$, $N = op("rows")("tB")$.

- `mma.nt.zero`: 将 `cD` 的状态置为 `valid = 1`, 锁存 `rows(cD) = M`、`cols(cD) = N`, 并覆盖写入乘积结果.
- `mma.nt.acc`: 要求 `cD` 已初始化 (`valid == 1`) 且 `rows(cD) == M`、`cols(cD) == N`, 否则触发 `CFG_USAGE_ERR`; 将乘积按 32-bit 整数回绕 (`wrap32`) 累加到 `cD`.

每个 `i8` 输入先符号扩展到 `i32` 再相乘累加:

```text
for 0 <= i < M:
    for 0 <= j < N:
        partial ← 0
        for 0 <= k < K:
            lhs ← sign_ext(tA[i,k])
            rhs ← sign_ext(tB[j,k])
            partial ← partial + lhs × rhs
        if zero:
            cD[i,j] ← partial
        else:  # acc
            cD[i,j] ← wrap32(cD[i,j] + partial)
```

`c0..c3` 相互独立, 软件可对单个 `cD` 连续沿 K 累加, 也可在 `c0..c3` 之间跨 K 交错累加.

== `vmma.nt.zero` 和 `vmma.nt.acc` <matrix-vmma-nt>

```asm
vmma.nt.zero cD, tA[row], tB
vmma.nt.acc  cD, tA[row], tB
```

左操作数为 `tA` 的第 `row` 行 (`row` 为 5-bit 立即数, 要求 `row < rows(tA)`), 且要求 $op("cols")("tA") = op("cols")("tB") = K$, 令 $N = op("rows")("tB")$.

- `vmma.nt.zero`: 置 `valid(cD) = 1`, 锁存 `rows(cD) = 1`、`cols(cD) = N`, 写入第 0 行结果.
- `vmma.nt.acc`: 要求 `valid(cD) == 1` 且 `rows(cD) == 1`、`cols(cD) == N`, 否则触发 `CFG_USAGE_ERR`.

```text
for 0 <= j < N:
    partial ← 0
    for 0 <= k < K:
        lhs ← sign_ext(tA[row,k])
        rhs ← sign_ext(tB[j,k])
        partial ← partial + lhs × rhs
    if zero:
        cD[0,j] ← partial
    else:  # acc
        cD[0,j] ← wrap32(cD[0,j] + partial)
```

== 累加器流出 (`DRAIN`) <matrix-drain>

`DRAIN` 将 `MatAcc` 寄存器 `cS` (`c0..c3`) 中的 `i32` 累加结果经反量化或格式转换写出到 `Acc` (`adrain`, `MV = 0`) 或 `Vec32` (`vdrain`, `MV = 1`). 流出操作为*非破坏性读取*, 不修改 `cS` 的值与有效状态 (直到下次 `mma.nt.zero cS` / `vmma.nt.zero cS` 覆盖).

#rivet-encoding-figure(drain-schema, caption: [累加器流出格式 (DRAIN, R4)])

```asm
adrain       aD, cS, vRow, vCol
adrain.add   aD, cS, vRow, vCol
adrain.f32   aD, cS
adrain.i32   aD, cS

vdrain       vD, cS, xRow, vCol
vdrain.add   vD, cS, xRow, vCol
vdrain.f32   vD, cS
vdrain.i32   vD, cS
```

形状与状态校验 (不满足时触发 `CFG_USAGE_ERR`):

- 均要求 `valid(cS) == 1`.
- `adrain*` (`MV = 0`): 要求 `rows(aD) == rows(cS)`、`cols(aD) == cols(cS)`; `adrain` 与 `adrain.add` 还要求 `len(vRow) == rows(cS)`、`len(vCol) == cols(cS)`.
- `vdrain*` (`MV = 1`): 要求 `rows(cS) == 1`、`len(vD) == cols(cS)`; `vdrain` 与 `vdrain.add` 还要求 `len(vCol) == cols(cS)` (行 scale 直接取 `x[xRow]` 的低 32 bit `f32` 位模式).

各 `funct3` 的执行语义 (`funct3 = 100..111` 保留):

- `adrain` (`funct3 = 000`) / `adrain.add` (`funct3 = 001`): 先转 `f32`, 再按行乘 `vRow`, 再按列乘 `vCol`, 两次乘法分别按 RNE 舍入; `.add` 进一步将结果按 `f32` RNE 累加到目的 `aD` 原值:

```text
for 0 <= i < rows(aD):
    for 0 <= j < cols(aD):
        t   ← round_f32(f32(cS[i,j]) × vRow[i])
        val ← round_f32(t × vCol[j])
        if add:
            aD[i,j] ← round_f32(aD[i,j] + val)
        else:
            aD[i,j] ← val
```

- `vdrain` (`funct3 = 000`) / `vdrain.add` (`funct3 = 001`): 行 scale 取 `sRow = f32_bits(x[xRow][31:0])`, `.add` 将反量化结果按 `f32` RNE 累加到目的 `vD` 原值:

```text
for 0 <= j < len(vD):
    t   ← round_f32(f32(cS[0,j]) × sRow)
    val ← round_f32(t × vCol[j])
    if add:
        vD[j] ← round_f32(vD[j] + val)
    else:
        vD[j] ← val
```

- `adrain.f32` / `vdrain.f32` (`funct3 = 010`): 无 scale 转换为 `f32` (`round_f32(f32(cS[...]))`), 编码中 `Row5 = 0`, `vCol5 = 0`.
- `adrain.i32` / `vdrain.i32` (`funct3 = 011`): 原始 `i32` 位模式导出 (`cS[...]`), 编码中 `Row5 = 0`, `vCol5 = 0`.

#example[
  沿 K 维分块累加并反量化输出到 `a0`; 若按 K 维分组量化 (不同组使用不同 scale), 可用 `adrain.add` 将各组反量化结果直接累加到同一 `f32` 目标寄存器:

  ```asm
  # Group 0 -> c0, 覆写初始化 a0
  mma.nt.zero  c0, tA0, tB0
  mma.nt.acc   c0, tA1, tB1
  adrain       a0, c0, vRow0, vCol0

  # Group 1 -> c1, 累加到 a0
  mma.nt.zero  c1, tA2, tB2
  mma.nt.acc   c1, tA3, tB3
  adrain.add   a0, c1, vRow1, vCol1
  ```
]

= 逐元素运算、广播与掩码 <elementwise>

本章定义 Acc 和 Vec32 的逐元素运算、向量广播、比较、选择和掩码指令.

本章指令只写入目的寄存器的有效区域, 该区域由绑定的 `MC` 或 `VC` 决定. 同域操作数只校验有效形状一致 (不满足时触发 `CFG_USAGE_ERR`), 元素类型由指令编码确定.

`E_BIN`、`E_BCAST`、`E_UNARY` 和 `E_CMP` 共用固定位于 `[18:17]` 的 `dt2` 字段选择元素类型:

#manual-table(
  columns: (0.8fr, 0.8fr, 3.6fr),
  caption: [逐元素指令元素类型编码 (dt2[18:17])],
)[
  | `dt2`  | 类型   | 汇编后缀约定                                          |
  | :----: | :----: | ----------------------------------------------------- |
  | `00`   | `f32`  | 默认省略 (例如 `aadd`、`vcmp.lt`; 亦可显式写 `.f32`)  |
  | `01`   | `i32`  | 显式后缀 `.i32` (例如 `aadd.i32`、`vcmp.lt.i32`)      |
  | `10`   | `u32`  | 显式后缀 `.u32` (例如 `vmin.u32`、`vcmp.lt.u32`)      |
  | `11`   | 保留   | —                                                     |
]

二元操作与比较的 Scalar 右源截取低 32 bit, 按指令类型解释.

== 基础逐元素指令形式

以 `op` 表示合法逐元素操作, 基础形式包括:

```asm
aop{.dt}    aD, aA, aB
aopx{.dt}   aD, aA, xS

vop{.dt}    vD, vA, vB
vopx{.dt}   vD, vA, xS
```

例如:

```asm
aadd      a0, a1, a2       # f32 (默认省略 .f32)
vadd.i32  v0, v1, v2       # 32-bit 整数回绕加法
vaddx     v0, v1, x4       # f32 加 Scalar
vmin.u32  v0, v1, v2       # 无符号 32-bit 取小
```

`x` 表示右操作数来自 Scalar 寄存器.

矩阵二元操作的语义为:

```text
for 0 <= i < rows(D):
    for 0 <= j < cols(D):
        D[i,j] ← op(A[i,j], B[i,j])
```

向量二元操作的语义为:

```text
for 0 <= j < len(D):
    D[j] ← op(A[j], B[j])
```

Scalar 形式的语义为:

```text
value ← decode_scalar(xS)
D[p] ← op(A[p], value)
```

普通二元操作使用 R3 格式; `BX` 选择第二源为同域寄存器或 Scalar, `dt2[18:17]` 选择元素类型. `E_BIN` 的 `dom2` 只接受 Acc (`01`) 和 Vec32 (`11`), `00`/`10` 保留:

#rivet-encoding-figure(e-bin-schema, caption: [普通二元操作格式 (E_BIN)])

== 基础操作集合 <elementwise-ops>

`E_BIN` 与 `E_BCAST` 共用逐元素操作编码 `funct4 = {G, op3}`:

#manual-table(
  columns: (0.6fr, 0.8fr, 1.0fr, 2.8fr),
  caption: [逐元素公共操作编码 ({G, op3})],
)[
  | `G`  | `op3`  | 操作   | 合法 `dt2` 与说明                         |
  | ---- | ------ | ------ | ----------------------------------------- |
  | `0`  | `000`  | `add`  | `00` (`f32`), `01` (`i32` wrap32)         |
  | `0`  | `001`  | `sub`  | `00` (`f32`), `01` (`i32` wrap32)         |
  | `0`  | `010`  | `mul`  | `00` (`f32`), `01` (`i32` wrap32)         |
  | `0`  | `011`  | 保留   | —                                         |
  | `0`  | `100`  | `min`  | `00` (`f32`), `01` (`i32`), `10` (`u32`)  |
  | `0`  | `101`  | `max`  | `00` (`f32`), `01` (`i32`), `10` (`u32`)  |
  | `1`  | `000`  | `and`  | 按位操作, `dt2` 固定 `00`                 |
  | `1`  | `001`  | `or`   | 按位操作, `dt2` 固定 `00`                 |
  | `1`  | `010`  | `xor`  | 按位操作, `dt2` 固定 `00`                 |
  | `1`  | `011`  | `shl`  | 32-bit 逻辑左移, `dt2` 固定 `00`          |
  | `1`  | `100`  | `shr`  | 32-bit 逻辑右移, `dt2` 固定 `00`          |
  | `1`  | `101`  | `sra`  | 32-bit 算术右移, `dt2` 固定 `00`          |
]

#manual-table(
  columns: (1.2fr, 4.5fr),
  caption: [逐元素操作与指令类型支持],
)[
  | 类型            | 支持的操作                                                                                |
  | --------------- | ----------------------------------------------------------------------------------------- |
  | `f32` (默认)    | `add`, `sub`, `mul`, `min`, `max`, `abs`, `neg`, `fmadd`, `cmp`, `exp2/rcp/rsqrt.approx`  |
  | `i32` (`.i32`)  | `add`, `sub`, `mul`, `min`, `max`, `abs`, `neg`, `cmp`                                    |
  | `u32` (`.u32`)  | `min`, `max`, `cmp` (`add/sub/mul` 32-bit 回绕运算与 `.i32` 相同)                         |
  | 无类型 (按位)   | `and`, `or`, `xor`, `not`, `shl`, `shr`, `sra`, `select`, `maskx`                         |
]

基础二元操作只在 32-bit 域 (Acc/Vec32) 定义; 32-bit 整数 `add`, `sub`, `mul` 使用 wrap32 回绕.

#instruction-table(caption: [Acc/Vec32 基础逐元素指令])[
  | Instruction     | Format  | Operation               | Summary                                  |
  | :-------------: | :-----: | ----------------------- | ---------------------------------------- |
  | `{a,v}add{,x}`  | R3      | D[p] = A[p] + B/xS      | 逐元素加法 (`f32` 默认, `.i32` 整数).    |
  | `{a,v}sub{,x}`  | R3      | D[p] = A[p] - B/xS      | 逐元素减法 (`f32` 默认, `.i32` 整数).    |
  | `{a,v}mul{,x}`  | R3      | D[p] = A[p] × B/xS      | 逐元素乘法 (`f32` 默认, `.i32` 整数).    |
  | `{a,v}min{,x}`  | R3      | D[p] = min(A[p], B/xS)  | 逐元素取小 (`f32` 默认, `.i32`/`.u32`).  |
  | `{a,v}max{,x}`  | R3      | D[p] = max(A[p], B/xS)  | 逐元素取大 (`f32` 默认, `.i32`/`.u32`).  |
  | `{a,v}and{,x}`  | R3      | D[p] = A[p] and B/xS    | 逐元素按位与.                            |
  | `{a,v}or{,x}`   | R3      | D[p] = A[p] or B/xS     | 逐元素按位或.                            |
  | `{a,v}xor{,x}`  | R3      | D[p] = A[p] xor B/xS    | 逐元素按位异或.                          |
  | `{a,v}shl{,x}`  | R3      | D[p] = shl(A[p], B/xS)  | 逐元素逻辑左移.                          |
  | `{a,v}shr{,x}`  | R3      | D[p] = shr(A[p], B/xS)  | 逐元素逻辑右移.                          |
  | `{a,v}sra{,x}`  | R3      | D[p] = sra(A[p], B/xS)  | 逐元素算术右移.                          |
  | `{a,v}not`      | R2      | D[p] = not A[p]         | 逐元素按位取反.                          |
  | `{a,v}abs`      | R2      | D[p] = abs(A[p])        | 逐元素绝对值 (`f32` 默认, `.i32` 整数).  |
  | `{a,v}neg`      | R2      | D[p] = -A[p]            | 逐元素取负 (`f32` 默认, `.i32` 整数).    |
]

== 浮点逐元素规则 <elementwise-fma>

`fma` 运算使用 `fmadd` 助记符; 按 Acc/Vec32 的 f32 数据域列出. 这里只列三数据源形式, 其他操作数变体尚未定义.

#instruction-table(
  columns: (1fr, 0.5fr, 2fr, 2fr),
  caption: [融合乘加指令],
)[
  | Instruction   | Format  | Operation                     | Summary                             |
  | :-----------: | :-----: | ----------------------------- | ----------------------------------- |
  | `{a,v}fmadd`  | R4      | D[p] = fma(A[p], B[p], C[p])  | Acc/Vec32 融合乘加, 单次 f32 舍入.  |
]

`fmadd` 与 `select` 共用 R4 格式. 编码中的 `M5/C5` 字段指定 `select` 的掩码 `M` 或 `fmadd` 的加数 `C`.

#rivet-encoding-figure(e-r4-schema, caption: [select/fmadd 格式 (E_R4)])

f32 逐元素运算包括:

```asm
vadd   vD, vA, vB
vsub   vD, vA, vB
vmul   vD, vA, vB
vmin   vD, vA, vB
vmax   vD, vA, vB
vabs   vD, vA
vneg   vD, vA
vfmadd vD, vA, vB, vC
```

`fma` 定义为一次融合乘加:

$ D_i = op("round")_("f32")(A_i B_i + C_i) $

#warning[
  `fma(A, B, C)` 与先 `mul(A, B)` 再 `add(..., C)` 不保证数值等价, 因此编译器不能自动把 `mul` 与 `add` 合并成 `fma`.
]

算术和融合乘加遵循 IEEE 754 的 NaN 传播规则. `abs` 和 `neg` 的 NaN 输入产生 NaN. 逐元素 `min` 和 `max` 分别遵循 minNum 和 maxNum 语义. 只有一个操作数为 NaN 时返回另一个操作数, 两个操作数均为 NaN 时返回 NaN.

== 近似特殊函数 <elementwise-approx>

近似特殊函数对 Acc 或 Vec32 的 f32 有效区域逐元素求值.

`not`/`abs`/`neg` 与近似特殊函数同属一元操作族 (E_UNARY), 使用 R2 格式:

#rivet-encoding-figure(
  e-unary-schema,
  caption: [一元操作与特殊函数格式 (E_UNARY)],
)

#instruction-table(
  columns: (1.2fr, 0.5fr, 2fr, 2fr),
  caption: [近似特殊函数指令],
)[
  | Instruction          | Format  | Operation                  | Summary                |
  | :------------------: | :-----: | -------------------------- | ---------------------- |
  | `{a,v}exp2.approx`   | R2      | D[p] = exp2_approx(A[p])   | 逐元素计算 2 的幂.     |
  | `{a,v}rcp.approx`    | R2      | D[p] = rcp_approx(A[p])    | 逐元素计算倒数.        |
  | `{a,v}rsqrt.approx`  | R2      | D[p] = rsqrt_approx(A[p])  | 逐元素计算倒数平方根.  |
]

E_UNARY 的 funct3 = 110/111 编码保留.

基础 f32 近似函数为:

```asm
aexp2.approx  aD, aS
arcp.approx   aD, aS
arsqrt.approx aD, aS

vexp2.approx  vD, vS
vrcp.approx   vD, vS
vrsqrt.approx vD, vS
```

这些指令对有效区域逐元素执行. 向量形式为:

```text
for 0 <= j < len(D):
    D[j] ← f(S[j])
```

矩阵形式为:

```text
for 0 <= i < rows(D):
    for 0 <= j < cols(D):
        D[i,j] ← f(S[i,j])
```

近似函数规则如下. 数学定义为:

$ "exp2_approx"(x) = 2^x $
$ "rcp_approx"(x) = 1 / x $
$ "rsqrt_approx"(x) = 1 / sqrt(x) $

- 精度: 数学结果为有限非零值时, 结果的相对误差不超过 $2^(-10)$; 不要求正确舍入, 也不要求与其他实现逐位一致.
- 确定性: 同一实现上, 相同输入产生相同结果.
- 非正规数: 实现可将非正规输入冲刷为零后求值, 或将非正规结果冲刷为零 (FTZ), 冲刷保留符号; 数学结果为零或落入非正规范围时结果可为 $plus.minus 0$, 相对误差界不适用.
- 上溢: `exp2_approx` 结果上溢时返回 $+infinity$.
- 特殊值: 按下表求值; 其他有限输入按数学定义求值.

#manual-table(
  columns: (0.9fr, 1fr, 1fr, 1fr),
  caption: [近似函数特殊值规则],
)[
  | 输入 `x`      | `exp2_approx`  | `rcp_approx`  | `rsqrt_approx`  |
  | :-----------: | :------------: | :-----------: | :-------------: |
  | NaN           | NaN            | NaN           | NaN             |
  | $+infinity$   | $+infinity$    | $+0$          | $+0$            |
  | $-infinity$   | $+0$           | $-0$          | NaN             |
  | $+0$          | $1$            | $+infinity$   | $+infinity$     |
  | $-0$          | $1$            | $-infinity$   | $-infinity$     |
  | 有限 $x < 0$  | 按定义         | 按定义        | NaN             |
]

== 向量广播 <elementwise-bcast>

目的矩阵 `D` 和源矩阵 `A` 都是 Acc, 有效行数和列数分别相同; 向量源 `S` 是 Vec32. `.byrow` 取 `S[i]` 作用于第 `i` 行, 要求 `len(S) = rows(D)`. `.bycol` 取 `S[j]` 作用于第 `j` 列, 要求 `len(S) = cols(D)`. 元素类型由编码字段 `dt2[18:17]` 指定, 与 `E_BIN` 相同 (`f32` 默认省略, 整数写作 `.byrow.i32` / `.bycol.u32`).

向量广播使用 R3 格式; `E_BCAST` 的 `[27:26]` 和 `[20:19]` 保留为 0; `DIR` 选择按行/按列:

#rivet-encoding-figure(e-bcast-schema, caption: [向量广播格式 (E_BCAST)])

=== 按行广播

```asm
aopv.byrow aD, aA, vS
```

#instruction-table(
  columns: (1.2fr, 0.5fr, 2fr, 2fr),
  caption: [向量按行广播指令],
)[
  | Instruction    | Format  | Operation                   | Summary                |
  | :------------: | :-----: | --------------------------- | ---------------------- |
  | `aaddv.byrow`  | R3      | D[i,j] = A[i,j] + S[i]      | 向量按行广播加法.      |
  | `asubv.byrow`  | R3      | D[i,j] = A[i,j] - S[i]      | 向量按行广播减法.      |
  | `amulv.byrow`  | R3      | D[i,j] = A[i,j] × S[i]      | 向量按行广播乘法.      |
  | `aminv.byrow`  | R3      | D[i,j] = min(A[i,j], S[i])  | 向量按行广播取小.      |
  | `amaxv.byrow`  | R3      | D[i,j] = max(A[i,j], S[i])  | 向量按行广播取大.      |
  | `aandv.byrow`  | R3      | D[i,j] = A[i,j] and S[i]    | 向量按行广播按位与.    |
  | `aorv.byrow`   | R3      | D[i,j] = A[i,j] or S[i]     | 向量按行广播按位或.    |
  | `axorv.byrow`  | R3      | D[i,j] = A[i,j] xor S[i]    | 向量按行广播按位异或.  |
  | `ashlv.byrow`  | R3      | D[i,j] = shl(A[i,j], S[i])  | 向量按行广播逻辑左移.  |
  | `ashrv.byrow`  | R3      | D[i,j] = shr(A[i,j], S[i])  | 向量按行广播逻辑右移.  |
  | `asrav.byrow`  | R3      | D[i,j] = sra(A[i,j], S[i])  | 向量按行广播算术右移.  |
]

执行语义为:

```text
for 0 <= i < rows(D):
    for 0 <= j < cols(D):
        D[i,j] ← op(A[i,j], S[i])
```

例如:

```asm
amulv.byrow a0, a1, v0
```

表示:

$ "a0"_(i,j) = "a1"_(i,j) "v0"_i $

=== 按列广播

```asm
aopv.bycol aD, aA, vS
```

#instruction-table(
  columns: (1.2fr, 0.5fr, 2fr, 2fr),
  caption: [向量按列广播指令],
)[
  | Instruction    | Format  | Operation                   | Summary                |
  | :------------: | :-----: | --------------------------- | ---------------------- |
  | `aaddv.bycol`  | R3      | D[i,j] = A[i,j] + S[j]      | 向量按列广播加法.      |
  | `asubv.bycol`  | R3      | D[i,j] = A[i,j] - S[j]      | 向量按列广播减法.      |
  | `amulv.bycol`  | R3      | D[i,j] = A[i,j] × S[j]      | 向量按列广播乘法.      |
  | `aminv.bycol`  | R3      | D[i,j] = min(A[i,j], S[j])  | 向量按列广播取小.      |
  | `amaxv.bycol`  | R3      | D[i,j] = max(A[i,j], S[j])  | 向量按列广播取大.      |
  | `aandv.bycol`  | R3      | D[i,j] = A[i,j] and S[j]    | 向量按列广播按位与.    |
  | `aorv.bycol`   | R3      | D[i,j] = A[i,j] or S[j]     | 向量按列广播按位或.    |
  | `axorv.bycol`  | R3      | D[i,j] = A[i,j] xor S[j]    | 向量按列广播按位异或.  |
  | `ashlv.bycol`  | R3      | D[i,j] = shl(A[i,j], S[j])  | 向量按列广播逻辑左移.  |
  | `ashrv.bycol`  | R3      | D[i,j] = shr(A[i,j], S[j])  | 向量按列广播逻辑右移.  |
  | `asrav.bycol`  | R3      | D[i,j] = sra(A[i,j], S[j])  | 向量按列广播算术右移.  |
]

执行语义为:

```text
for 0 <= i < rows(D):
    for 0 <= j < cols(D):
        D[i,j] ← op(A[i,j], S[j])
```

例如:

```asm
amulv.bycol a0, a1, v0
```

表示:

$ "a0"_(i,j) = "a1"_(i,j) "v0"_j $

`bycol` 是逻辑列广播. 硬件可以按行读取矩阵, 然后在每个 lane 上选择 `S[j]`.

== 比较指令 <elementwise-cmp>

比较只在 Vec32 上定义, 分寄存器和 Scalar 两种形式; 比较元素类型由 `dt2[18:17]` 指定 (`00 = f32` 默认省略, `01 = i32`, `10 = u32`), 目的输出固定为 32-bit mask (`0xffffffff` 或 `0`).

比较使用 R4 格式, `BX` 选择第二源为同域寄存器或 Scalar; mask 目的为 `M5` 槽位:

#rivet-encoding-figure(e-cmp-schema, caption: [比较格式 (E_CMP)])

#instruction-table(
  columns: (1.2fr, 0.45fr, 1.9fr, 2.1fr),
  caption: [比较指令],
)[
  | Instruction    | Format  | Operation                           | Summary                                  |
  | :------------: | :-----: | ----------------------------------- | ---------------------------------------- |
  | `vcmp.eq`      | R4      | D[p] = mask(A[p] == B[p])           | 相等比较 (`f32` 默认, `.i32`/`.u32`).    |
  | `vcmp.ne`      | R4      | D[p] = mask(A[p] != B[p])           | 不等比较 (仅 `.i32`/`.u32`).             |
  | `vcmp.lt`      | R4      | D[p] = mask(A[p] < B[p])            | 小于比较 (`f32` 默认, `.i32`/`.u32`).    |
  | `vcmp.ge`      | R4      | D[p] = mask(A[p] >= B[p])           | 大于等于比较 (仅 `.i32`/`.u32`).         |
  | `vcmp.le`      | R4      | D[p] = mask(A[p] <= B[p])           | 小于等于比较 (仅 `f32`).                 |
  | `vcmp.unord`   | R4      | D[p] = mask(unordered(A[p], B[p]))  | 浮点无序比较 (仅 `f32`).                 |
  | `vcmpx.eq`     | R4      | D[p] = mask(A[p] == xS)             | Scalar 相等比较 (`f32`/`.i32`/`.u32`).   |
  | `vcmpx.ne`     | R4      | D[p] = mask(A[p] != xS)             | Scalar 不等比较 (仅 `.i32`/`.u32`).      |
  | `vcmpx.lt`     | R4      | D[p] = mask(A[p] < xS)              | Scalar 小于比较 (`f32`/`.i32`/`.u32`).   |
  | `vcmpx.ge`     | R4      | D[p] = mask(A[p] >= xS)             | Scalar 大于等于比较 (仅 `.i32`/`.u32`).  |
  | `vcmpx.le`     | R4      | D[p] = mask(A[p] <= xS)             | Scalar 小于等于比较 (仅 `f32`).          |
  | `vcmpx.unord`  | R4      | D[p] = mask(unordered(A[p], xS))    | Scalar 浮点无序比较 (仅 `f32`).          |
]

比较指令产生 mask 数据:

```asm
vcmp.COND{.dt}   vM, vA, vB
vcmpx.COND{.dt}  vM, vA, xS
```

整数条件为 `eq/ne/lt/ge`, `gt` 与 `le` 由交换两个源操作数获得; f32 条件为 `eq/lt/le/unord`, `ord` 由 `unord` 结果取反获得, `ne` 由 `eq` 结果取反获得.

任一操作数为 NaN 时, `eq`、`lt` 和 `le` 为假, `unord` 为真.

执行语义为:

```text
for 0 <= j < len(D):
    D[j] ← mask(predicate(A[j], B[j]))
```

== 选择指令 <elementwise-select>

#instruction-table(
  columns: (1fr, 0.5fr, 2fr, 2.1fr),
  caption: [选择指令],
)[
  | Instruction    | Format  | Operation                  | Summary                         |
  | :------------: | :-----: | -------------------------- | ------------------------------- |
  | `{a,v}select`  | R4      | D[p] = M[p] ? A[p] : B[p]  | mask 非零时选择 A, 否则选择 B.  |
]

select 按位选择: 根据 mask 在两个已经计算好的值之间选择 (`a/v` 数据使用 `u32` mask). Acc mask 可由 `amask.*` 生成; Vec32 mask 可由 `vcmp` 产生.

```asm
aselect aD, aM, aA, aB
vselect vD, vM, vA, vB
```

执行语义为:

```text
if M[p] != 0:
    D[p] ← A[p]
else:
    D[p] ← B[p]
```

== 掩码指令 <elementwise-mask>

mask 在目的有效区域内改写数据值, 保留区域之外写入显式 fill 值; 有效区域之外的物理位置保持原值.

mask 使用 R4 格式; `[16:12]` 为 fill, `FS` 选择其来源 (立即数 `fill5` 或 Scalar `xFill`); `[21:17]` 为 Scalar 边界 `xBound`, 按操作解释为 `xBounds`, `xLen` 或 `xDelta`:

#rivet-encoding-figure(e-mask-schema, caption: [mask 格式 (E_MASK)])

#instruction-table(
  columns: (1fr, 0.5fr, 2fr, 2fr),
  caption: [掩码指令],
)[
  | Instruction    | Format  | Operation                                          | Summary                                                   |
  | :------------: | :-----: | -------------------------------------------------- | --------------------------------------------------------- |
  | `amask.tail`   | R4      | D[i,j] = (i < nRows && j < nCols) ? S[i,j] : fill  | 保留行列坐标小于 `xBounds` 中 `nRows`, `nCols` 的源元素.  |
  | `amask.tril`   | R4      | D[i,j] = (j - i <= xDelta) ? S[i,j] : fill         | 保留满足 $j-i <= "xDelta"$ 的源元素.                      |
  | `amask.triu`   | R4      | D[i,j] = (j - i >= xDelta) ? S[i,j] : fill         | 保留满足 $j-i >= "xDelta"$ 的源元素.                      |
  | `vmask.tail`   | R4      | D[j] = (j < xLen) ? S[j] : fill                    | 保留 lane 索引小于 xLen 的源元素.                         |
  | `amaskx.tail`  | R4      | 同 `amask.tail`, `fill` 取自 `xFill`               | Acc 尾部掩码, 使用 Scalar 原始 32-bit 填充值.             |
  | `amaskx.tril`  | R4      | 同 `amask.tril`, `fill` 取自 `xFill`               | Acc 下三角掩码, 使用 Scalar 原始 32-bit 填充值.           |
  | `amaskx.triu`  | R4      | 同 `amask.triu`, `fill` 取自 `xFill`               | Acc 上三角掩码, 使用 Scalar 原始 32-bit 填充值.           |
  | `vmaskx.tail`  | R4      | 同 `vmask.tail`, `fill` 取自 `xFill`               | Vec32 尾部掩码, 使用 Scalar 原始 32-bit 填充值.           |
]

`mask` 的填充值由 5-bit 立即数 `fill5` 直接编码对应类型的 32-bit 常量 (`fill5[4] = 0` 为 `f32`, 默认省略后缀; `fill5[4] = 1` 为 `i32`, 汇编加 `.i32` 后缀; `00000` 表示全零 `0x00000000`, 通用). `maskx` 直接取 `xFill` 的低 32 位作为填充值的原始位模式, 无需类型后缀.

#manual-table(
  columns: (0.9fr, 1.2fr, 2.8fr),
  caption: [fill5 常量码表],
)[
  | `fill5`  | 常量                 | 类型与说明                           |
  | -------- | -------------------- | ------------------------------------ |
  | `00000`  | `+0` (`0x00000000`)  | 通用 (`f32`/`i32`/`u32` 位模式一致)  |
  | `00001`  | `+1.0`               | `f32`                                |
  | `00010`  | `-1.0`               | `f32`                                |
  | `00011`  | `+2.0`               | `f32`                                |
  | `00100`  | `-2.0`               | `f32`                                |
  | `00101`  | `+0.5`               | `f32`                                |
  | `00110`  | `-0.5`               | `f32`                                |
  | `00111`  | $+infinity$          | `f32`                                |
  | `01000`  | $-infinity$          | `f32`                                |
  | `10001`  | `+1`                 | `i32` (`.i32`)                       |
  | `10010`  | `-1`                 | `i32` (`.i32`)                       |
  | `10011`  | `+2`                 | `i32` (`.i32`)                       |
  | `10100`  | `-2`                 | `i32` (`.i32`)                       |
  | 其余     | —                    | 保留                                 |
]

矩阵 mask:

```asm
amask.tail  D, S, xBounds, fill
amaskx.tail D, S, xBounds, xFill

amask.tril  D, S, xDelta, fill
amaskx.tril D, S, xDelta, xFill
amask.triu  D, S, xDelta, fill
amaskx.triu D, S, xDelta, xFill
```

`amask.tail` 和 `amaskx.tail` 按寄存器内坐标判断边界. `xBounds` 的低 32 位给出保留的行数 `nRows`, 高 32 位给出保留的列数 `nCols`. 三角掩码将 `xDelta` 解释为有符号 Scalar 值.

向量 mask:

```asm
vmask.tail  D, S, xLen, fill
vmaskx.tail D, S, xLen, xFill
```

=== 公共语义

所有 mask 指令在目的有效区域内按同一规则执行:

```text
D[p] ← keep(p) ? S[p] : fill
```

矩阵形式遍历 `rows(D) × cols(D)`, 向量形式遍历 `len(D)`. `xLen` 给出向量尾部掩码保留的 lane 数. 每种掩码的立即数形式与 Scalar 形式使用相同的 `keep` 条件.

#manual-table(
  columns: (1.4fr, 3fr),
  inset: 3.5pt,
  caption: [掩码保留条件],
)[
  | 指令          | `keep`                    |
  | ------------- | ------------------------- |
  | `amask.tail`  | `i < nRows && j < nCols`  |
  | `amask.tril`  | `j - i <= xDelta`         |
  | `amask.triu`  | `j - i >= xDelta`         |
  | `vmask.tail`  | `j < xLen`                |
]

三角 mask 的边界相等时保留元素. 例如 `xDelta = 0` 对 `tril` 保留主对角线及其下方元素, 对 `triu` 保留主对角线及其上方元素; `xDelta = 1` 对 `tril` 额外保留主对角线上方一条对角线.

== 示例

=== Attention score 的 causal mask

```asm
amask.tril aScore, aScore, xDelta, -inf
```

其逻辑含义是:

$
  "aScore"_(i,j) = cases(
    "old_score"_(i,j) & "if" j - i <= "xDelta",
    -infinity & "else",
  )
$

其中 `xDelta` 已经由全局 query/key 起点计算得到.

=== Vec32 的逐元素 softmax 后处理

```asm
vsub           v0, vScore, vMax
vmul           v1, v0, vLog2e
vexp2.approx   v2, v1
vrcp.approx    v3, vSum
vmul           vOut, v2, v3
```

= 规约 <reduction>

本章定义矩阵规约和向量规约. 规约将多个元素合并为一个或多个结果.

== 规约指令格式

行规约每行产生一个 Vec32 元素. 除基础 `sum/max/min` 外, 行规约还定义了 `sumsq`, `absmax` 与 `argmax`; 向量规约另含 f32 `sumsq` 与 `argmax`.

#instruction-table(caption: [规约指令])[
  | Instruction            | Format  | Operation                                                           | Summary                                         |
  | :--------------------: | :-----: | ------------------------------------------------------------------- | ----------------------------------------------- |
  | `areduce.rows.sum`     | R2      | $"vD"[i] = sum_j "aS"[i,j]$                                         | 将 Acc 按行求和到 Vec32.                        |
  | `areduce.rows.max`     | R2      | $"vD"[i] = max_j "aS"[i,j]$                                         | 将 Acc 按行取最大到 Vec32.                      |
  | `areduce.rows.min`     | R2      | $"vD"[i] = min_j "aS"[i,j]$                                         | 将 Acc 按行取最小到 Vec32.                      |
  | `areduce.rows.sumsq`   | R2      | $"vD"[i] = sum_j "aS"[i,j]^2$                                       | 将 Acc 每行有效元素的平方和写入 Vec32.          |
  | `areduce.rows.absmax`  | R2      | $"vD"[i] = max_j abs("aS"[i,j])$                                    | 将 Acc 每行有效元素的绝对值最大写入 Vec32.      |
  | `areduce.rows.argmax`  | R4      | $"vIdx"[i] = "best_index"$ #linebreak() $"vVal"[i] = "best_value"$  | 将每行最大值的索引与值分别写入两个 Vec32.       |
  | `vreduce.sum`          | R2      | $"vD"[j] = sum_k "vS"[k]$                                           | 将 f32 Vec32 的有效 lane 求和, 广播到 Vec32.    |
  | `vreduce.max`          | R2      | $"vD"[j] = max_k "vS"[k]$                                           | 将 f32 Vec32 的有效 lane 取最大, 广播到 Vec32.  |
  | `vreduce.min`          | R2      | $"vD"[j] = min_k "vS"[k]$                                           | 将 f32 Vec32 的有效 lane 取最小, 广播到 Vec32.  |
  | `vreduce.sumsq`        | R2      | $"vD"[j] = sum_k "vS"[k]^2$                                         | 将 f32 Vec32 的有效 lane 平方和, 广播到 Vec32.  |
  | `vreduce.argmax`       | R4      | $"vIdx"[j] = "best_index"$ #linebreak() $"vVal"[j] = "best_value"$  | 将最大值的逻辑索引与值分别广播到两个 Vec32.     |
]

表中 `best_index` 和 `best_value` 为 `argmax_tree` 的输出, 定义见 @reduce-argmax.

普通单目的规约使用 R2 格式:

#rivet-encoding-figure(red-schema, caption: [规约格式 (AREDUCE/VREDUCE)])

`areduce.rows.argmax` 和 `vreduce.argmax` 使用 R4 双目的变体, 各自写两个 Vec32 目的寄存器:

#rivet-encoding-figure(
  areduce-argmax-schema,
  caption: [argmax 格式 (AREDUCE, R4 双目的变体)],
)

#rivet-encoding-figure(
  vreduce-argmax-schema,
  caption: [argmax 格式 (VREDUCE, R4 双目的变体)],
)

基础矩阵规约形式为:

```asm
areduce.rows.OP   vD, aS
```

其中$"OP" in {"sum", "max", "min", "sumsq", "absmax"}$

```asm
areduce.rows.sum    vD, aS
areduce.rows.max    vD, aS
areduce.rows.min    vD, aS
areduce.rows.sumsq  vD, aS
areduce.rows.absmax vD, aS
areduce.rows.argmax vIdx, vVal, aS
```

向量规约的形式为:

```asm
vreduce.sum       vD, vS
vreduce.max       vD, vS
vreduce.min       vD, vS
vreduce.sumsq     vD, vS
vreduce.argmax    vIdx, vVal, vS
```

== 矩阵按行规约 <reduce-areduce>

=== `areduce.rows.*`

源 Acc 的有效 shape 为:

$
  R & = op("rows")("aS") \
  C & = op("cols")("aS")
$

普通行规约将源 `aS` 按 `f32` 解释、输出 `f32` 结果到 `vD`, 要求目的有效长度等于源的有效行数 (否则触发 `CFG_USAGE_ERR`):

$
  op("len")("vD") & = R
$

普通行规约对每一行的有效元素执行固定的相邻二叉树规约. `sum` 和 `sumsq` 在每个加法节点将结果舍入到最接近的 `f32` 值, 距离相等时取偶数 (RNE). 树的定义如下:

```text
tree_reduce(nodes, pair_op):
    level ← nodes
    while length(level) > 1:
        next ← []
        for 0 <= k and 2*k+1 < length(level):
            next.append(pair_op(level[2*k], level[2*k+1]))
        if length(level) is odd:
            next.append(level[length(level)-1])
        level ← next
    return level[0]
```

每一层从左到右合并相邻节点; 奇数个节点时, 最右节点不参与本层运算, 原样直通到下一层. 有效 shape 非空, 因此 `tree_reduce` 总能返回一个元素.

各普通行规约的表达式如下表所示.

#manual-table(
  columns: (1.2fr, 3fr),
  inset: 3.5pt,
  caption: [行规约操作],
)[
  | 指令                   | 规约表达式                                        |
  | ---------------------- | ------------------------------------------------- |
  | `areduce.rows.sum`     | `tree_reduce(row, add_f32_rne)`                   |
  | `areduce.rows.max`     | `tree_reduce(row, pair_max)`                      |
  | `areduce.rows.min`     | `tree_reduce(row, pair_min)`                      |
  | `areduce.rows.sumsq`   | `tree_reduce([round_f32(x_j^2)]_j, add_f32_rne)`  |
  | `areduce.rows.absmax`  | `tree_reduce([absmax_leaf(x_j)]_j, pair_max)`     |
]

`pair_max` 和 `pair_min` 的比较规则为: 一方为 NaN 时返回另一方, 两方均为 NaN 时返回左操作数; 两方均为数值且比较结果相等时, `max` 在 `+0` 与 `-0` 中返回 `+0`, `min` 返回 `-0`, 其他相等值返回左操作数.

`absmax` 的每个叶先经过 `absmax_leaf(x)` 映射: NaN 视为 `+0`, 其他值取绝对值; 然后对有效叶执行 `pair_max`. 因此单元素、`-0` 和全 NaN 的 `absmax` 都得到非负结果.

#note[
  `absmax` 只定义行规约形式. 它把取绝对值的叶映射和量化 scale 的 NaN 规则 (NaN 视为 `+0`) 融合进规约树, 适用于为 `aquant.rows.q8s32` 预先计算每行 scale; 若拆成 `aabs` 与 `areduce.rows.max`, 全 NaN 行会得到 NaN 而不是 `+0`.

  Vec32 侧没有对应的量化 scale 使用场景. 非 NaN 输入可由 `vabs` 后接 `vreduce.max` 组合得到; 分块累积还需要 `vabs` 配合逐 lane 的 `vmax`, 因此 `vreduce.absmax` 不会减少指令数.
]

== 向量规约 <reduce-vreduce>

=== Vec32 浮点规约

对于:

```asm
vreduce.sum   vD, vS
vreduce.max   vD, vS
vreduce.min   vD, vS
vreduce.sumsq vD, vS
```

源 `vS` 按 `f32` 解释, 结果以 `f32` 写入 `vD`. 设 $N = op("len")("vS")$, `vreduce` 用相邻二叉树规约 `vS[0..N-1]`, 再将结果写入 `vD` 的每个有效 lane.

#manual-table(
  columns: (1fr, 3fr),
  inset: 3.5pt,
  caption: [向量规约操作],
)[
  | 指令             | 规约表达式                                        |
  | ---------------- | ------------------------------------------------- |
  | `vreduce.sum`    | `tree_reduce(vS, add_f32_rne)`                    |
  | `vreduce.max`    | `tree_reduce(vS, pair_max)`                       |
  | `vreduce.min`    | `tree_reduce(vS, pair_min)`                       |
  | `vreduce.sumsq`  | `tree_reduce([round_f32(vS[j]^2)], add_f32_rne)`  |
]

== 最大值与索引规约 <reduce-argmax>

```asm
areduce.rows.argmax vIdx, vVal, aS
vreduce.argmax vIdx, vVal, vS
```

两条指令都从 `f32` 源数据中找出最大值, 将逻辑索引写入 `u32` 目的 `vIdx`, 将数值写入 `f32` 目的 `vVal`.

`argmax_tree` 使用 @reduce-areduce 定义的相邻二叉树, 每个节点携带一个索引和对应的值. 两个候选均为数值时取较大者, 数值相等时取较小的逻辑索引, 包括 `+0` 和 `-0` 相等的情况. 只有一个候选为 NaN 时取另一个候选, 两者均为 NaN 时保留左侧候选. 因此, 全部候选均为 NaN 时返回索引 0 和第一个候选的 NaN 位模式.

`areduce.rows.argmax` 对 Acc 的每一有效行分别求最大值. 索引为行内的列号, 两个目的 Vec32 的有效长度均须等于源 Acc 的有效行数.

```text
for 0 <= i < rows(aS):
    (best_index, best_value) ← argmax_tree((j, aS[i,j]) for 0 <= j < cols(aS))
    vIdx[i] ← best_index
    vVal[i] ← best_value
```

`vreduce.argmax` 在源向量的有效 lane 中求最大值. 索引为源向量的 lane 号. 两个结果分别广播到对应目的向量的全部有效 lane.

```text
(best_index, best_value) ← argmax_tree((j, vS[j]) for 0 <= j < len(vS))
for 0 <= j < len(vIdx):
    vIdx[j] ← best_index
for 0 <= j < len(vVal):
    vVal[j] ← best_value
```

== 规约的 NaN 规则

#important[
  下表汇总规约指令的 NaN 处理.

  #manual-table(
    caption: [规约的 NaN 规则],
  )[
    | 规约                   | 有数值和 NaN                      | 全部为 NaN          | 说明                                         |
    | ---------------------- | --------------------------------- | ------------------- | -------------------------------------------- |
    | `sum` / `sumsq`        | 结果为 NaN                        | 结果为 NaN          | NaN 沿加法树传播.                            |
    | `max` / `min`          | 忽略 NaN, 得到数值结果            | 结果为 NaN          | 一方为 NaN 时返回另一方.                     |
    | `absmax`               | NaN 视为 `+0`                     | 结果为 `+0`         | 用于量化 scale.                              |
    | `areduce.rows.argmax`  | 忽略 NaN, 索引和值对应数值最大者  | 索引为 0, 值为 NaN  | 每行产生一组索引和值. 数值并列时取较小索引.  |
    | `vreduce.argmax`       | 忽略 NaN, 索引和值对应数值最大者  | 索引为 0, 值为 NaN  | 索引和值分别广播. 数值并列时取较小索引.      |
  ]
]

== 示例

=== RMSNorm 行规约

设每行有 $N$ 个有效元素. `xInvN` 和 `xEps` 的低 32 位分别保存 $1/N$ 和 $epsilon$ 的 `f32` 位模式. 各中间向量均为 `f32`, 有效长度等于 `aX` 的有效行数.

```asm
areduce.rows.sumsq vSumSq, aX
vmulx              vMeanSq, vSumSq, xInvN
vaddx              vMeanSq, vMeanSq, xEps
vrsqrt.approx      vInv, vMeanSq
amulv.byrow        aY, aX, vInv
```

这段代码按行计算均方, 加上 $epsilon$ 后取近似平方根倒数, 再用该值缩放对应行. 若还需应用模型的逐列权重, 可继续执行 `amulv.bycol`.

$
  "vMeanSq"_i & = (1/N) sum_(j=0)^(N-1) ("aX"_(i,j))^2 + epsilon \
   "aY"_(i,j) & = "aX"_(i,j) op("rsqrt.approx")("vMeanSq"_i)
$

= 量化与反量化 <quantization>

本章定义 Acc 与 Tile 之间基于每行显式 scale 的量化与反量化转换 (`aquant` / `tdequant`). 矩阵乘累加器 `MatAcc` 的反量化流出见 @matrix-drain.

#instruction-table(
  columns: (1.5fr, 0.5fr, 2.5fr, 1.8fr),
  caption: [量化与反量化指令],
)[
  | Instruction          | Format  | Operation                                  | Summary                                       |
  | :------------------: | :-----: | ------------------------------------------ | --------------------------------------------- |
  | `aquant.rows.q8s32`  | R4      | tD[i,j] = quant_q8s32(aS[i,j], vScale[i])  | 用每行 Vec32 scale 将 Acc 量化为 q8s32 Tile.  |
  | `tdequant.rows.f32`  | R4      | aD[i,j] = f32(tS[i,j]) × vScale[i]         | 用每行 Vec32 scale 将 Tile 反量化为 f32 Acc.  |
]

== QNT 编码 <quantization-qnt>

QNT 使用 R4 格式 (`[21:17]` 保留为 0). `qf3[27:25]` 选择量化格式, 当前只定义 `000` (`q8s32`); `funct3[24:22]` 选择量化 (`000`) 或反量化 (`001`):

#rivet-encoding-figure(qnt-schema, caption: [量化与反量化格式 (QNT)])

#manual-table(
  columns: (0.6fr, 1.8fr, 0.8fr, 0.8fr, 0.9fr),
  caption: [QNT 的操作编码],
)[
  | `funct3`  | 指令                 | vScl5     | S5    | D5    |
  | `000`     | `aquant.rows.q8s32`  | 行 scale  | Acc   | Tile  |
  | `001`     | `tdequant.rows.f32`  | 行 scale  | Tile  | Acc   |
]

`vScl5` 为 `Vec32` `f32` 行 scale 源; `funct3` 的其他组合和 `qf3` 的其他值保留.

== 矩阵量化与反量化 <quantization-quant>

```asm
aquant.rows.q8s32 tD, aS, vScale
tdequant.rows.f32 aD, tS, vScale
```

`aquant` 将 `aS` 按 `f32` 解释, 对每个有效行 `i` 使用 `vScale[i]` 作为该行 scale 量化为 `i8` 写入 `tD[i,:]`; `tdequant` 将 `tS` 按 `i8` 解释, 对每个有效行反量化为 `f32` 写入 `aD[i,:]`. 两者均要求目的与源的有效行列数相同, 且 `len(vScale) == rows(S)` (否则触发 `CFG_USAGE_ERR`).

`q8s32` 使用 `i8` 量化值, 每行配一个 `f32` scale. 对一行有效元素 $x_j$ ($0 <= j < N$), 定义

$ q_j = op("sat_rne")(x_j / s), $

其中 `sat_rne` 先按 RNE 舍入到整数, 再饱和到 $[-127, 127]$; 当 $x_j / s$ 为 NaN 时 $q_j = 0$. `aquant` 将 $q_j$ 写入目的 Tile 的对应行; `tdequant` 计算

$ "aD"[i,j] = op("f32")("tS"[i,j]) times "vScale"[i]. $

= 指令集清单 <instructions>

本章是全书的指令索引, 按 `Instruction`, `Format` 和章节组织; 每条指令的 Operation 与 Summary 见对应章节. 逐元素指令的 `f32` 后缀默认省略, `.i32`/`.u32` 变体不在这里重复展开.

== 清单说明

元素类型的合法取值以对应章节的每行说明为准; 带固定类型后缀的指令 (如 `aquant.rows.q8s32`) 直接按该类型解释. 比较条件取独立子集: 整数为 `eq/ne/lt/ge`, f32 为 `eq/lt/le/unord`; 整数的 `gt`/`le` 由交换操作数获得, `ord` 由 `unord` 取反获得.

Scalar 指令集为 RV64IM, 其指令不在本清单. 各类尚未定义的变体均不作为已分配编码处理.

== 标量与同步

详细语义见 @scalar-sync.

#instruction-index(caption: [同步指令清单])[
  | Instruction   | Format  | Section       |
  | :-----------: | :-----: | :------------ |
  | `fence.mem`   | Z       | @scalar-sync  |
  | `fence.sa`    | Z       | @scalar-sync  |
  | `fence.all`   | Z       | @scalar-sync  |
  | `kernel.end`  | Z       | @scalar-sync  |
]

== 配置与绑定指令

详细语义见 @configuration.

#instruction-index(caption: [配置与绑定指令清单])[
  | Instruction        | Format  | Section    |
  | :----------------: | :-----: | :--------- |
  | `mc.seti`          | I       | @cfg-seti  |
  | `vc.seti`          | I       | @cfg-seti  |
  | `md.seti`          | I       | @cfg-seti  |
  | `md.seti.t`        | I       | @cfg-seti  |
  | `mc.setx`          | R4      | @cfg-reg   |
  | `vc.setx`          | R4      | @cfg-reg   |
  | `md.setx`          | R4      | @cfg-reg   |
  | `md.setx.t`        | R4      | @cfg-reg   |
  | `{mc,vc,md}.copy`  | R4      | @cfg-reg   |
  | `{mc,md}.setw`     | R4      | @cfg-reg   |
  | `bind.cfg`         | R4      | @cfg-bind  |
  | `bind.mem`         | R4      | @cfg-bind  |
]

== 地址与访存指令

详细语义见 @memory.

#instruction-index(caption: [地址与访存指令清单])[
  | Instruction     | Format  | Section      |
  | :-------------: | :-----: | :----------- |
  | `tload`         | R2      | @mem-block   |
  | `tstore`        | R2      | @mem-block   |
  | `aload`         | R2      | @mem-block   |
  | `astore`        | R2      | @mem-block   |
  | `vload`         | R2      | @mem-block   |
  | `vstore`        | R2      | @mem-block   |
  | `tload.gather`  | R4      | @mem-gather  |
  | `vload.gather`  | R4      | @mem-gather  |
]

== 填充与搬运

详细语义见 @data-movement.

#instruction-index(caption: [填充与搬运指令清单])[
  | Instruction     | Format  | Section        |
  | :-------------: | :-----: | :------------- |
  | `tfill`         | I       | @fill-instr    |
  | `tfillx`        | R2      | @fill-instr    |
  | `tcopy`         | R2      | @copy-instr    |
  | `afill`         | I       | @fill-instr    |
  | `afill.i32`     | I       | @fill-instr    |
  | `afillx`        | R2      | @fill-instr    |
  | `acopy`         | R2      | @copy-instr    |
  | `vfill`         | I       | @fill-instr    |
  | `vfill.i32`     | I       | @fill-instr    |
  | `vfillx`        | R2      | @fill-instr    |
  | `vcopy`         | R2      | @copy-instr    |
  | `ainsert.row`   | R4      | @row-move-acc  |
  | `aextract.row`  | R4      | @row-move-acc  |
  | `vinsert`       | R4      | @lane-move     |
  | `vbroadcast`    | R4      | @lane-move     |
]

== 矩阵乘、点积与累加器流出

详细语义见 @matrix.

#instruction-index(caption: [矩阵乘、点积与流出指令清单])[
  | Instruction     | Format  | Section          |
  | :-------------: | :-----: | :--------------- |
  | `mma.nt.zero`   | R4      | @matrix-mma      |
  | `mma.nt.acc`    | R4      | @matrix-mma      |
  | `vmma.nt.zero`  | R4      | @matrix-vmma-nt  |
  | `vmma.nt.acc`   | R4      | @matrix-vmma-nt  |
  | `adrain`        | R4      | @matrix-drain    |
  | `adrain.add`    | R4      | @matrix-drain    |
  | `adrain.f32`    | R4      | @matrix-drain    |
  | `adrain.i32`    | R4      | @matrix-drain    |
  | `vdrain`        | R4      | @matrix-drain    |
  | `vdrain.add`    | R4      | @matrix-drain    |
  | `vdrain.f32`    | R4      | @matrix-drain    |
  | `vdrain.i32`    | R4      | @matrix-drain    |
]

== 逐元素运算、广播与掩码

详细语义见 @elementwise.


#instruction-index(caption: [Acc 基础逐元素指令清单])[
  | Instruction  | Format  | Section           |
  | :----------: | :-----: | :---------------- |
  | `aadd`       | R3      | @elementwise-ops  |
  | `aaddx`      | R3      | @elementwise-ops  |
  | `asub`       | R3      | @elementwise-ops  |
  | `asubx`      | R3      | @elementwise-ops  |
  | `amul`       | R3      | @elementwise-ops  |
  | `amulx`      | R3      | @elementwise-ops  |
  | `amin`       | R3      | @elementwise-ops  |
  | `aminx`      | R3      | @elementwise-ops  |
  | `amax`       | R3      | @elementwise-ops  |
  | `amaxx`      | R3      | @elementwise-ops  |
  | `aand`       | R3      | @elementwise-ops  |
  | `aandx`      | R3      | @elementwise-ops  |
  | `aor`        | R3      | @elementwise-ops  |
  | `aorx`       | R3      | @elementwise-ops  |
  | `axor`       | R3      | @elementwise-ops  |
  | `axorx`      | R3      | @elementwise-ops  |
  | `ashl`       | R3      | @elementwise-ops  |
  | `ashlx`      | R3      | @elementwise-ops  |
  | `ashr`       | R3      | @elementwise-ops  |
  | `ashrx`      | R3      | @elementwise-ops  |
  | `asra`       | R3      | @elementwise-ops  |
  | `asrax`      | R3      | @elementwise-ops  |
  | `anot`       | R2      | @elementwise-ops  |
  | `aabs`       | R2      | @elementwise-ops  |
  | `aneg`       | R2      | @elementwise-ops  |
]

#instruction-index(caption: [Vec32 基础逐元素指令清单])[
  | Instruction  | Format  | Section           |
  | :----------: | :-----: | :---------------- |
  | `vadd`       | R3      | @elementwise-ops  |
  | `vaddx`      | R3      | @elementwise-ops  |
  | `vsub`       | R3      | @elementwise-ops  |
  | `vsubx`      | R3      | @elementwise-ops  |
  | `vmul`       | R3      | @elementwise-ops  |
  | `vmulx`      | R3      | @elementwise-ops  |
  | `vmin`       | R3      | @elementwise-ops  |
  | `vminx`      | R3      | @elementwise-ops  |
  | `vmax`       | R3      | @elementwise-ops  |
  | `vmaxx`      | R3      | @elementwise-ops  |
  | `vand`       | R3      | @elementwise-ops  |
  | `vandx`      | R3      | @elementwise-ops  |
  | `vor`        | R3      | @elementwise-ops  |
  | `vorx`       | R3      | @elementwise-ops  |
  | `vxor`       | R3      | @elementwise-ops  |
  | `vxorx`      | R3      | @elementwise-ops  |
  | `vshl`       | R3      | @elementwise-ops  |
  | `vshlx`      | R3      | @elementwise-ops  |
  | `vshr`       | R3      | @elementwise-ops  |
  | `vshrx`      | R3      | @elementwise-ops  |
  | `vsra`       | R3      | @elementwise-ops  |
  | `vsrax`      | R3      | @elementwise-ops  |
  | `vnot`       | R2      | @elementwise-ops  |
  | `vabs`       | R2      | @elementwise-ops  |
  | `vneg`       | R2      | @elementwise-ops  |
]

#instruction-index(caption: [融合乘加指令清单])[
  | Instruction  | Format  | Section           |
  | :----------: | :-----: | :---------------- |
  | `afmadd`     | R4      | @elementwise-fma  |
  | `vfmadd`     | R4      | @elementwise-fma  |
]

#instruction-index(caption: [近似特殊函数指令清单])[
  | Instruction      | Format  | Section              |
  | :--------------: | :-----: | :------------------- |
  | `aexp2.approx`   | R2      | @elementwise-approx  |
  | `arcp.approx`    | R2      | @elementwise-approx  |
  | `arsqrt.approx`  | R2      | @elementwise-approx  |
  | `vexp2.approx`   | R2      | @elementwise-approx  |
  | `vrcp.approx`    | R2      | @elementwise-approx  |
  | `vrsqrt.approx`  | R2      | @elementwise-approx  |
]

#instruction-index(caption: [向量按行广播指令清单])[
  | Instruction    | Format  | Section             |
  | :------------: | :-----: | :------------------ |
  | `aaddv.byrow`  | R3      | @elementwise-bcast  |
  | `asubv.byrow`  | R3      | @elementwise-bcast  |
  | `amulv.byrow`  | R3      | @elementwise-bcast  |
  | `aminv.byrow`  | R3      | @elementwise-bcast  |
  | `amaxv.byrow`  | R3      | @elementwise-bcast  |
  | `aandv.byrow`  | R3      | @elementwise-bcast  |
  | `aorv.byrow`   | R3      | @elementwise-bcast  |
  | `axorv.byrow`  | R3      | @elementwise-bcast  |
  | `ashlv.byrow`  | R3      | @elementwise-bcast  |
  | `ashrv.byrow`  | R3      | @elementwise-bcast  |
  | `asrav.byrow`  | R3      | @elementwise-bcast  |
]

#instruction-index(caption: [向量按列广播指令清单])[
  | Instruction    | Format  | Section             |
  | :------------: | :-----: | :------------------ |
  | `aaddv.bycol`  | R3      | @elementwise-bcast  |
  | `asubv.bycol`  | R3      | @elementwise-bcast  |
  | `amulv.bycol`  | R3      | @elementwise-bcast  |
  | `aminv.bycol`  | R3      | @elementwise-bcast  |
  | `amaxv.bycol`  | R3      | @elementwise-bcast  |
  | `aandv.bycol`  | R3      | @elementwise-bcast  |
  | `aorv.bycol`   | R3      | @elementwise-bcast  |
  | `axorv.bycol`  | R3      | @elementwise-bcast  |
  | `ashlv.bycol`  | R3      | @elementwise-bcast  |
  | `ashrv.bycol`  | R3      | @elementwise-bcast  |
  | `asrav.bycol`  | R3      | @elementwise-bcast  |
]

#instruction-index(caption: [比较指令清单])[
  | Instruction    | Format  | Section           |
  | :------------: | :-----: | :---------------- |
  | `vcmp.eq`      | R4      | @elementwise-cmp  |
  | `vcmp.ne`      | R4      | @elementwise-cmp  |
  | `vcmp.lt`      | R4      | @elementwise-cmp  |
  | `vcmp.ge`      | R4      | @elementwise-cmp  |
  | `vcmp.le`      | R4      | @elementwise-cmp  |
  | `vcmp.unord`   | R4      | @elementwise-cmp  |
  | `vcmpx.eq`     | R4      | @elementwise-cmp  |
  | `vcmpx.ne`     | R4      | @elementwise-cmp  |
  | `vcmpx.lt`     | R4      | @elementwise-cmp  |
  | `vcmpx.ge`     | R4      | @elementwise-cmp  |
  | `vcmpx.le`     | R4      | @elementwise-cmp  |
  | `vcmpx.unord`  | R4      | @elementwise-cmp  |
]

#instruction-index(caption: [选择指令清单])[
  | Instruction  | Format  | Section              |
  | :----------: | :-----: | :------------------- |
  | `aselect`    | R4      | @elementwise-select  |
  | `vselect`    | R4      | @elementwise-select  |
]

#instruction-index(caption: [掩码指令清单])[
  | Instruction    | Format  | Section            |
  | :------------: | :-----: | :----------------- |
  | `amask.tail`   | R4      | @elementwise-mask  |
  | `amask.tril`   | R4      | @elementwise-mask  |
  | `amask.triu`   | R4      | @elementwise-mask  |
  | `vmask.tail`   | R4      | @elementwise-mask  |
  | `amaskx.tail`  | R4      | @elementwise-mask  |
  | `amaskx.tril`  | R4      | @elementwise-mask  |
  | `amaskx.triu`  | R4      | @elementwise-mask  |
  | `vmaskx.tail`  | R4      | @elementwise-mask  |
]

== 规约

详细语义见 @reduction.

#instruction-index(caption: [规约指令清单])[
  | Instruction            | Format  | Section          |
  | :--------------------: | :-----: | :--------------- |
  | `areduce.rows.sum`     | R2      | @reduce-areduce  |
  | `areduce.rows.max`     | R2      | @reduce-areduce  |
  | `areduce.rows.min`     | R2      | @reduce-areduce  |
  | `areduce.rows.sumsq`   | R2      | @reduce-areduce  |
  | `areduce.rows.absmax`  | R2      | @reduce-areduce  |
  | `areduce.rows.argmax`  | R4      | @reduce-argmax   |
  | `vreduce.sum`          | R2      | @reduce-vreduce  |
  | `vreduce.max`          | R2      | @reduce-vreduce  |
  | `vreduce.min`          | R2      | @reduce-vreduce  |
  | `vreduce.sumsq`        | R2      | @reduce-vreduce  |
  | `vreduce.argmax`       | R4      | @reduce-argmax   |
]

== 量化与反量化

详细语义见 @quantization.

#instruction-index(caption: [量化与反量化指令清单])[
  | Instruction          | Format  | Section              |
  | :------------------: | :-----: | :------------------- |
  | `aquant.rows.q8s32`  | R4      | @quantization-quant  |
  | `tdequant.rows.f32`  | R4      | @quantization-quant  |
]
