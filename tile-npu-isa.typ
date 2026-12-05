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
  本手册描述 Tile NPU 的物理指令集。
]
#outline()

#heading(level: 1, numbering: none)[前言]

本手册定义 Tile NPU 的物理指令集（Tile-oriented ISA）。@overview 给出架构状态、数值规则、内存模型、异常模型与指令编码；@ctrl-cfg 至 @reduction 按功能族定义全部 NPU 指令的语义；@instructions 汇总全部已命名指令及其二进制编码。

记法约定：
+ 指令助记符、寄存器名与字段名使用等宽字体（如 `vadd`、`a0`、`rows`）。
+ 花括号表示该位置可取的一组文本，展开为所有对应助记符。例如 `{t,a}{load,store}` 表示 `tload`、`tstore`、`aload` 和 `astore`。
+ 汇编按目的操作数在前、源操作数在后的顺序书写；scale 与索引等附加源通常排在数据源之后。
+ 指令表的 Operation 列用赋值式描述指令效果。下标默认遍历目的寄存器的有效区域，例如 `D[i,j] = A[i,j] + B[i,j]` 表示对所有有效 `(i, j)` 逐元素相加。矩阵下标写 `[i,j]`，向量下标写 `[j]`，兼写两者时用 `[p]`。`D` 为目的，`A`、`B`、`S` 为源。

指令表与伪代码中的通用操作数记号：

#manual-table(
  columns: (1.2fr, 5fr),
  caption: [通用操作数记号],
)[
  | 记号                         | 含义                                                                                  |
  | ---------------------------- | ------------------------------------------------------------------------------------- |
  | `D`                          | 目的寄存器，对应汇编操作数 `tD`、`aD`、`vD`、`cD`                                     |
  | `A`、`B`                     | 第一、第二源寄存器，对应 `tA`、`tB`、`aA`、`aB`、`vA`、`vB`                           |
  | `S`                          | 单源、广播向量源或累加器源 `cS`                                                       |
  | `C`                          | 融合乘加的加数，对应 `aC` 或 `vC`                                                     |
  | `imm`                        | 立即数                                                                                |
  | `xS`、`xBase`                | Scalar 源操作数（寄存器编号）；其值记为 `x[xS]`、`x[xBase]`                           |
  | `x[r]`                       | Scalar 寄存器 `r` 的值                                                                |
  | `xBounds`、`xLen`、`xDelta`  | 掩码边界操作数（Scalar）：打包行列数 / 长度 / 有符号对角线偏移，见 @elementwise-mask  |
  | `[i,j]`                      | 矩阵元素索引                                                                          |
  | `[j]`                        | 向量 lane 索引                                                                        |
  | `[p]`                        | 矩阵与向量共用表达式的元素坐标：矩阵为 `[i,j]`，向量为 `[j]`                          |
  | `[rd,j]`、`[rs,j]`           | 行操作选中的目的 / 源行号                                                             |
]

Operation 列使用的函数记号：

#manual-table(
  columns: (1.6fr, 5fr),
  caption: [Operation 函数记号],
)[
  | 记号                      | 含义                                                   |
  | ------------------------- | ------------------------------------------------------ |
  | `min(A, B)`、`max(A, B)`  | 逐元素取小 / 取大，按 IEEE 754 minNum / maxNum 语义    |
  | `abs(A)`                  | 逐元素绝对值                                           |
  | `quant_q8s32(...)`        | 量化函数，定义见 @quantization                         |
  | `fma(A, B, C)`            | 融合乘加 $A × B + C$，单次 `f32` RNE 舍入              |
  | $sum_j$、$max_j$          | 对下标 $j$ 规约：求和 / 取大                           |
  | $"sumsq"_j$               | 对下标 $j$ 求平方和                                    |
  | $max_j abs(...)$          | 对下标 $j$ 取绝对值最大                                |
  | $op("argmax")_j$          | 对下标 $j$ 取最大值索引                                |
  | `f32(A)`                  | 转换为 `f32`                                           |
  | `sext(v)`、`zext(v)`      | 有符号扩展 / 零扩展                                    |
  | `bf16_to_f32(imm)`        | 将 16-bit BF16 位模式零扩展并左移 16 bit 得到 `f32`    |
  | `exp2_approx(A)`          | `f32` 近似 $2^x$，规则见 @elementwise-approx           |
  | `rcp_approx(A)`           | `f32` 近似 $1 / x$，规则见 @elementwise-approx         |
  | `rsqrt_approx(A)`         | `f32` 近似 $1 / sqrt(x)$，规则见 @elementwise-approx   |
  | `decode_scalar(xS)`       | 将 Scalar 寄存器 `xS` 的低 32 bit 解释为 `f32` 位模式  |
  | `tree_reduce(...)`        | 相邻两两规约树，定义见 @reduce-areduce                 |
  | `add_f32_rne(a, b)`       | `f32` 加法，单次 RNE 舍入，定义见 @reduce-areduce      |
  | `pair_max`                | 规约取大，定义见 @reduce-areduce                       |
  | `absmax_leaf(x)`          | NaN 视为 `+0`，否则取绝对值，定义见 @reduce-areduce    |
]

= 指令集概览 <overview>

== 编程模型 <model>

本节定义架构状态、数值与浮点规则、执行模型、内存可见性及异常停机流程。

=== 架构状态

==== 数据寄存器

#manual-table(
  columns: (1.1fr, 0.85fr, 1.4fr, 1.65fr, 2.0fr),
  caption: [数据寄存器与数据域],
)[
  | 寄存器类型  | 汇编名称   | 物理容量                                           | 绑定配置（复位默认）      | 主要用途                                    |
  | :---------: | :--------: | -------------------------------------------------- | ------------------------- | ------------------------------------------- |
  | Tile        | `t0..t31`  | $32 times 32 times 8$ bit #linebreak() $= 1$ KiB   | `(mc_id, md_id) = (0,0)`  | 矩阵输入、权重与量化中间结果                |
  | Acc         | `a0..a15`  | $32 times 32 times 32$ bit #linebreak() $= 4$ KiB  | `(mc_id, md_id) = (0,0)`  | 通用 32-bit 2D 矩阵（VPU、LSU 与矩阵输出）  |
  | Vec32       | `v0..v31`  | $32 times 32$ bit #linebreak() $= 128$ B           | `(vc_id, md_id) = (0,0)`  | 行状态、scale、规约结果与向量计算           |
  | MatAcc      | `c0..c3`   | $32 times 32 times 32$ bit #linebreak() $= 4$ KiB  | 无                        | 矩阵乘与点积专用逻辑累加器                  |
  | Scalar      | `x0..x31`  | $64$ bit $= 8$ B                                   | 无                        | 访存基址、循环、索引、标量 scale 与控制值   |
]

五类寄存器对应五个数据域。标量域由 RV64IM 指令操作（见 @scalar-sync），其余数据域由本手册定义的 NPU 指令操作。

Tile、Vec32 和 Scalar 各有 32 个寄存器，Acc 有 16 个，MatAcc 定义 `c0..c3` 共 4 个。Tile、Acc 和 MatAcc 最大尺寸为 $32 times 32$，Vec32 为 32 lane；有效尺寸 `rows`、`cols`、`len` 的合法范围为 $[1, 32]$。

`MatAcc`（`c0..c3`）仅由 `mma` / `vmma` 写入、由 `adrain` / `vdrain` 读出。每个 `cK` 维护状态 `(valid, rows, cols)`：复位及 kernel 启动时 `valid = 0`；执行 `mma.nt.zero` 或 `vmma.nt.zero` 时置 `valid = 1` 并按输入形状锁存 `rows` 和 `cols`。

==== 共享配置寄存器与绑定表

配置寄存器独立于数据寄存器，分为 `MC`、`VC` 和 `MD` 三组，每组 8 个槽位（`0..7`）：

#manual-table(
  columns: (1.25fr, 0.9fr, 1.15fr, 1.75fr, 1.95fr),
  caption: [共享配置寄存器],
)[
  | 配置组                | 汇编名称    | 适用数据域        | 配置字段                           | `0` 号只读默认值                                                                    |
  | :-------------------: | :---------: | :---------------: | ---------------------------------- | ----------------------------------------------------------------------------------- |
  | `MC`：2D 矩阵形状     | `mc0..mc7`  | Tile、Acc         | `rows`（6b）、`cols`（6b）         | `rows = 32, cols = 32`                                                              |
  | `VC`：1D 向量长度     | `vc0..vc7`  | Vec32             | `len`（6b）                        | `len = 32`                                                                          |
  | `MD`：访存视图描述符  | `md0..md7`  | Tile、Acc、Vec32  | `stride_bytes`（u32）、`tf`（1b）  | Tile：`32 B, tf=0` #linebreak() Acc：`128 B, tf=0` #linebreak() Vec32：`4 B, tf=0`  |
]

- *绑定机制*：每个 `Tile` / `Acc` 寄存器保存绑定槽号 `(mc_id, md_id)`（各 3 bit），每个 `Vec32` 寄存器保存 `(vc_id, md_id)`（各 3 bit）。指令执行时先读取绑定槽号，再从对应配置组取得有效形状和访存视图。
- *复位与默认槽 `0`*：复位及每次 kernel 启动时，所有数据寄存器的绑定槽号置为 `(0, 0)`，可写槽 `mc1..mc7`、`vc1..vc7` 和 `md1..md7` 清零（零值形状视为未配置，使用未配置形状槽触发 `CFG_USAGE_ERR`）。`mc0`、`vc0` 和 `md0` 为只读默认槽；合法编码下以 `0` 号槽为目的的配置写指令作为空操作忽略。
- *`md0` 默认步长*：寄存器绑定 `md0` 时，访存按指令所属数据域采用上表默认连续步长（`32 B` / `128 B` / `4 B`，`tf = 0`）。显式零步长视图可写入 `md1..md7`。

访存基址由标量寄存器 `xBase` 提供，整块访存另带按数据域缩放的 10-bit 无符号偏移。所有访存地址均按 64-bit 无符号整数计算。

对 `Vec32` 一维内存视图，元素字节地址为：

$ op("addr")(j) = "eff_addr" + j dot "zext64"("stride_bytes") $

对 `Tile` 和 `Acc` 二维内存视图（`elem_bytes` 对 Tile 为 1，对 Acc 为 4），正常坐标映射（`tf = 0`）的元素字节地址为：

$
  op("addr")(i,j) = "eff_addr" + i dot "zext64"("stride_bytes") + j dot "elem_bytes"
$

`MD` 的 `tf` 字段（`0 = normal`，`1 = transpose`）仅对块 `Tile` 访存（`tload` / `tstore`）合法；`Acc` 访存、`Vec32` 访存及 `gather` 访存使用 `tf != 0` 的描述符时触发 `CFG_USAGE_ERR`。

=== 数值格式与浮点规则 <numeric-rules>

本 ISA 涉及以下四类元素数值解释：

- `i8`：8-bit 有符号二进制补码整数（$[-128, 127]$），用于 `Tile` 矩阵输入及 `q8s32` 量化值。
- `i32`：32-bit 有符号二进制补码整数，用于 `MatAcc` 内部累加；超出 32-bit 时按低 32 位回绕（`wrap32`）。
- `u32`：32-bit 无符号整数，用于 `argmax` 输出索引、`gather` 输入索引及 `amask.tail` 打包边界。
- `f32`：IEEE 754 binary32 单精度浮点数，用于 `Acc` / `Vec32` 全部算术、流出、规约与量化运算。

浮点运算遵循以下统一规则：

- *舍入模式*：所有精确算术（`E_BIN`、`E_BCAST`、`E_FMA`、`DRAIN`、规约加法树、`tdequant`）均采用最近偶数舍入（RNE）。不维护可编程舍入模式或浮点异常标志寄存器（不触发浮点算术异常）。
- *NaN 规则*：算术运算与 `fmadd` 遵循 IEEE 754 NaN 传播规则（产生静默 NaN；payload 透传或规范化为 `0x7fc00000` 由实现确定，同一实现上须保持确定性）。`abs` 与 `neg` 仅翻转或清零符号位，NaN 输入仍产生 NaN。逐元素 `min` / `max` 遵循 `minNum` / `maxNum` 语义：单侧为 NaN 时返回另一侧数值，两侧均为 NaN 时返回 NaN。规约与量化的特殊 NaN 规则分别见 @reduction 与 @quantization。
- *非正规数*：精确 `f32` 算术保留 IEEE 754 非正规数语义；近似特殊函数（`exp2.approx`、`rcp.approx`、`rsqrt.approx`）允许对非正规输入或结果执行保符号冲刷为零（FTZ），详见 @elementwise-approx。

=== 硬件线程与执行

一个 Tile NPU 硬件线程（hart）由 RV64IM 标量前端和 NPU 数据通路组成，共享同一套架构状态：五个数据域的数据寄存器、共享配置寄存器 `MC`/`VC`/`MD`、绑定表及程序计数器 `pc`。本手册只定义单 hart 模型。

标量前端负责取指、分支和标量计算；NPU 指令访问数据寄存器、配置和内存。指令定长 32-bit，按 `pc` 从内存取指；`q[1:0] = 11` 按 RISC-V 规范执行，其余按本手册执行。

除非另有说明，指令的架构效果按程序序对后续指令可见。实现可以并行或重排执行，但须保持架构效果等价。标量与 NPU 之间的访存顺序见 @memory-model。`fence.mem`、`fence.sa`、`fence.all` 提供显式完成边界，`kernel.end` 报告 kernel 完成并隐含 `fence.all`（见 @scalar-sync）。

=== 内存模型 <memory-model>

内存按字节寻址，采用小端序，地址宽 64-bit（NPU 有效物理地址范围为平台定义的 `u48` 字节地址）。标量访存按 RISC-V 规范执行，要求自然对齐。NPU 访存按有效基址 `eff_addr` 与绑定 `MD` 描述符的坐标映射逐元素计算地址；元素地址按元素字节宽自然对齐（`Tile` 1 字节对齐，`Acc`/`Vec32` 4 字节对齐），访存范围恰好覆盖有效区域。

NPU 访存异步完成。同一后端的 NPU load 与 store 的读写结果须与按程序序执行一致。标量 store 写入的字节对程序序在后的 NPU load（含 gather）可见。

若 NPU load（含 gather）后接标量 store，或 NPU store 后接标量 load 或 store，且访问字节重叠，软件须在两者之间执行 `fence.mem` 或 `fence.all` 以保证程序序。

=== 异常模型与主机交互 <exception-model>

Tile NPU 不支持核内异常恢复。任意异常发生时，硬件在 `ERR_FLAGS` 中置位对应标志并进入 `FAULT` 态停机，由主机读取状态后重置并启动下一任务。

==== 主机可见控制与状态寄存器

主机通过平台 MMIO 或顶层控制接口访问以下寄存器（各寄存器的 MMIO 地址偏移以及 `CTRL` 中 `START`/`RESET` 的位定义由平台确定）：

#manual-table(
  columns: (1.0fr, 0.5fr, 0.6fr, 3.6fr),
  caption: [主机可见控制与异常状态寄存器],
)[
  | 寄存器       | 位宽  | 权限     | 语义                                                                                                |
  | ------------ | :---: | :------: | --------------------------------------------------------------------------------------------------- |
  | `CTRL`       | 32b   | Host W   | 写 `START` 启动 kernel（清零异常与可写配置槽、重置绑定表为 `0`、`c0..c3` 置无效）；写 `RESET` 复位  |
  | `ENTRY_PC`   | 64b   | Host RW  | kernel 入口地址（须 4 字节对齐）                                                                    |
  | `STATUS`     | 32b   | Host R   | `[1:0]` 为运行态：`00 = IDLE`，`01 = RUNNING`，`10 = DONE`，`11 = FAULT`                            |
  | `ERR_FLAGS`  | 32b   | Host R   | 32-bit 异常位图，各位置 1 后保持至下次 `START` 或 `RESET`；非零时进入 `FAULT`                       |
  | `ERR_PC`     | 64b   | Host R   | 首个同步异常指令的 PC；无同步异常时为 0                                                             |
  | `ERR_ADDR`   | 64b   | Host R   | 首个访存异常对应的有效地址；无访存异常或异步后端未上报地址时为 0                                    |
]

==== `ERR_FLAGS` 异常位图

#rivet-flags-figure(err-flags-schema, caption: [ERR_FLAGS 32-bit 异常状态位图])

#manual-table(
  columns: (0.4fr, 1.5fr, 0.9fr, 3.2fr),
  caption: [ERR_FLAGS 异常位定义],
)[
  | Bit       | 名称                   | 检测阶段    | 触发条件                                                                                                                                                                                                                 |
  | :-:       | ---------------------- | ----------- | ------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------ |
  | `0`       | `INST_MISALIGN`        | 标量前端    | 取指、分支或跳转目标 PC 非 4 字节对齐                                                                                                                                                                                    |
  | `1`       | `INST_FAULT`           | 标量前端    | 取指总线访问错误                                                                                                                                                                                                         |
  | `2`       | `ILLEGAL_INST`         | 标量前端    | 未分配编码、非零保留位、越界寄存器或配置槽编号（`a16..31`、`c4..31`、`mc/vc/md 8..31`、`bind` 越界）、`argmax` 目的同号（`vIdx == vVal`）                                                                                |
  | `3`       | `SCALAR_MEM_MISALIGN`  | 标量前端    | RV64IM 标量 load/store 地址未自然对齐                                                                                                                                                                                    |
  | `4`       | `SCALAR_MEM_FAULT`     | 标量前端    | RV64IM 标量 load/store 总线访问错误                                                                                                                                                                                      |
  | `5`       | `CFG_VALUE_ERR`        | 标量前端    | 写配置槽 `1..7` 的字段值非法（`rows`/`cols`/`len` 不在 $[1, 32]$、`md.setx` 超出 `u32`）                                                                                                                                 |
  | `6`       | `CFG_USAGE_ERR`        | 标量前端    | NPU 指令运行前校验失败：未配置形状槽、形状不匹配、`md.tf != 0` 用于非块 Tile 访存、gather 索引长度不足、`mma.nt.acc`/`vmma.nt.acc`/`adrain`/`vdrain` 读取未初始化 `cS`、`vdrain` 源 `rows(cS) != 1`、行或 lane 索引越界  |
  | `7`       | `NPU_MEM_MISALIGN`     | 标量 / DMA  | NPU 访存元素地址未自然对齐（`Acc`/`Vec32` 非 4 字节对齐）                                                                                                                                                                |
  | `8`       | `NPU_MEM_FAULT`        | 标量 / DMA  | NPU 访存地址超出 `u48` / 平台范围，或外部内存总线访问错误                                                                                                                                                                |
  | `9`       | `MXU_ERR`              | 矩阵单元    | 矩阵单元执行错误                                                                                                                                                                                                         |
  | `10`      | `ECALL_STOP`           | 标量前端    | 执行 RV64IM `ecall`                                                                                                                                                                                                      |
  | `11`      | `EBREAK_STOP`          | 标量前端    | 执行 RV64IM `ebreak`                                                                                                                                                                                                     |
  | `12..31`  | `reserved`             | —           | 固定为 0                                                                                                                                                                                                                 |
]

==== 停机与异常优先级

+ *启动*：主机在 `IDLE`、`DONE` 或 `FAULT` 态下设置 `ENTRY_PC` 并向 `CTRL` 写入 `START`。硬件清零 `ERR_FLAGS`、`ERR_PC`、`ERR_ADDR` 及可写配置槽 `1..7`，将绑定表置为 `(0, 0)`，将 `c0..c3` 置为 `valid = 0`，随后进入 `RUNNING` 态从 `ENTRY_PC` 取指执行。
+ *正常完成*：执行 `kernel.end`（隐含 `fence.all`）等待全部后端工作完成后进入 `DONE` 态并通知主机。
+ *单条 NPU 指令异常优先级*：当一条指令同时满足多个异常条件时，按 `ILLEGAL_INST` > `CFG_VALUE_ERR` / `CFG_USAGE_ERR` > `NPU_MEM_MISALIGN` > `NPU_MEM_FAULT` 的顺序上报优先级最高者。
+ *同步异常（bit 0..7、10..11）*：在标量写回级判定。出错指令不提交，冲刷后续指令；硬件置位 `ERR_FLAGS` 对应位并锁存 `ERR_PC`（访存异常同时锁存 `ERR_ADDR`），停止取指，待此前已发出的总线事务排空后进入 `FAULT` 态并通知主机。
+ *异步异常（bit 8..9）*：后端上报错误时立即置位 `ERR_FLAGS` 对应位（若为异步 `NPU_MEM_FAULT` 且此前无锁存地址，则锁存首个故障地址至 `ERR_ADDR`）；前端停止取指与提交新命令，待其余总线事务排空后进入 `FAULT` 态并通知主机。异步异常为非精确异常，并发错误按位保留在 `ERR_FLAGS` 中。
+ *主机处理*：主机检测到 `STATUS == FAULT` 后读取 `ERR_FLAGS`、`ERR_PC` 和 `ERR_ADDR` 定位故障，随后通过 `RESET` 或下一次 `START` 重启。

== 指令分类 <classification>

ISA 按五个数据域及其数据流划分功能族：

#manual-table(
  columns: (1.4fr, 1.5fr, 2fr, 3fr),
  caption: [功能族总览],
)[
  | 功能族              | 主要数据流                                              | 架构职责                                              | 助记符入口                                                                                           |
  | ------------------- | ------------------------------------------------------- | ----------------------------------------------------- | ---------------------------------------------------------------------------------------------------- |
  | 标量与同步          | Scalar ↔ Scalar #linebreak() 后端 → 完成边界            | 标量计算与控制流、后端同步及 kernel 结束              | RV64IM #linebreak() `fence.mem`、`fence.sa`、`fence.all`、`kernel.end`                               |
  | 配置与绑定          | Scalar → MC、VC、MD #linebreak() 槽号 → 绑定表          | 设置共享 shape 与访存步长、绑定数据寄存器到槽位       | `{mc,vc,md}.seti`、`{mc,vc,md}.setx` #linebreak() `bind.{cfg,mem}`                                   |
  | 地址与访存          | 内存 ↔ `t/a/v`                                          | 由标量基址与绑定 `MD` 执行整块与 gather 访存          | `{t,a,v}{load,store}` #linebreak() `{t,v}load.gather`                                                |
  | 填充与搬运          | 域内 #linebreak() `a` ↔ `v` #linebreak() Scalar ↔ lane  | 填充、复制、行搬运、lane 搬运和广播                   | `{a,v}{fill,fillx,copy}` #linebreak() `a{insert,extract}.row` #linebreak() `v{insert,broadcast}`     |
  | 矩阵乘、流出与量化  | `t` × `t` → `c` → `a/v` #linebreak() `a` ↔ `t`          | `i8` 矩阵乘/点积（`i32` 累加）、反量化流出与按行量化  | `mma`、`vmma` #linebreak() `adrain`、`vdrain` #linebreak() `aquant.rows.q8s32`、`tdequant.rows.f32`  |
  | 逐元素、广播与掩码  | `a/v` 同域 #linebreak() Acc ↔ Vec32 广播                | `f32` 算术、融合乘加、近似特殊函数与掩码填充          | `{a,v}op`、`{a,v}fmadd` #linebreak() `.byrow`、`.bycol` #linebreak() `amask.*`、`vmask.tail`         |
  | 规约                | `a` → `v` #linebreak() `v` → `v`                        | 行规约、向量规约、平方和、绝对值最大与 argmax         | `areduce.rows.*` #linebreak() `vreduce.*`                                                            |
]

== 指令空间组织 <instruction-space>

所有指令（标量与非标量）均为定长 32-bit，按指令字最低两位 `q[1:0]` 划分空间（沿用 RISC-V 的 quadrant 命名）。`q = 11` 用于 RV64IM 标量指令；非标量空间 `00`、`01`、`10` 按执行引擎分配，具体指令族编码见 @major-opcodes。

#manual-table(
  columns: (0.5fr, 1.1fr, 3fr),
  caption: [非标量指令空间分配],
)[
  | `q`   | 执行引擎         | 内容                                                                                           |
  | :-:   | ---------------- | ---------------------------------------------------------------------------------------------- |
  | `00`  | VPU              | `f32` 逐元素计算、向量广播、掩码与规约                                                         |
  | `01`  | LSU 与数据搬运   | 矩阵和向量访存、gather、填充、复制、行与 lane 搬运                                             |
  | `10`  | MXU、量化与控制  | `major4[31:30] = 00` 用于矩阵乘、流出与量化；`01` 用于配置、绑定与系统控制；`10` 与 `11` 保留  |
]

== 指令格式 <encoding>

标量指令格式见 RISC-V 规范。所有非标量指令均以 `major4[31:28]` 开头、以 `q[1:0]` 结尾，中间位段按格式与 `major4` 解释。

=== 格式分类

#manual-table(
  columns: (0.6fr, 3fr, 3.2fr),
  caption: [非标量指令格式],
)[
  | 格式  | 中间字段 `[27:2]`                         | 主要用途                                     |
  | :---: | ----------------------------------------- | -------------------------------------------- |
  | R     | `sel3 + funct3 + aux5 + 3 × field5`       | 计算、规约、gather、寄存器搬运和配置 / 绑定  |
  | M     | `sel3 + funct3 + uimm10 + xBase5 + D/S5`  | 整块 load / store                            |
  | I     | `sel2 + funct3 + imm16 + D5/slot5`        | 立即数填充与配置槽写入                       |
  | Z     | `rsv3 + funct3 + rsv20`                   | 同步与 kernel 结束                           |
]

=== 位段布局

#rivet-format-figure(fmt-r-schema, caption: [R 格式：通用寄存器与控制指令])

#rivet-format-figure(fmt-m-schema, caption: [M 格式：缩放偏移整块访存])

#rivet-format-figure(fmt-i-schema, caption: [I 格式：16-bit 立即数])

#rivet-format-figure(fmt-z-schema, caption: [Z 格式：无显式操作数])

=== 选择子与字段简写

`sel2` / `sel3` 为 2-bit / 3-bit 选择子，具体含义由 `major4` 解释；承载数据域编码时记为 `dom2`。`funct3` 为操作选择。常用选择子与辅助字段简写如下：

#manual-table(
  columns: (1fr, 5.6fr),
  caption: [选择子与字段简写],
)[
  | 简写       | 含义                                                                                |
  | ---------- | ----------------------------------------------------------------------------------- |
  | `dom2`     | 架构数据域选择：`00` Tile、`01` Acc、`11` Vec32；`10` 保留                          |
  | `BX`       | 第二源选择（`[25]`）：`0` 选择同域寄存器 `B`，`1` 选择 Scalar 寄存器 `xS`           |
  | `IS`       | 索引来源选择（`[25]`）：`0` 选择 `index5` 中的立即数，`1` 选择 Scalar 寄存器索引    |
  | `DIR`      | 广播方向（`[25]`）：`0` 表示按行，`1` 表示按列                                      |
  | `MV`       | `DRAIN` 输出域选择（`[27]`）：`0` 表示 `adrain`（Acc），`1` 表示 `vdrain`（Vec32）  |
  | `TF`       | `md.setx` 转置标志（`[25]`）：`0` 表示 `normal`，`1` 表示 `transpose`               |
  | `BM`       | `CFG_BIND` 目标选择（`[25]`）：`0` 绑定形状（`MC`/`VC`），`1` 绑定访存（`MD`）      |
  | `fmt3`     | `MMA` 输入格式（`[27:25]`）：`000 = i8`，其余保留                                   |
  | `qf3`      | `QNT` 量化格式（`[27:25]`）：`000 = q8s32`，其余保留                                |
  | `xBound5`  | Scalar 边界寄存器字段（`[21:17]`）：按指令解释为 `xBounds`、`xLen` 或 `xDelta`      |
  | `index5`   | 5-bit 索引字段（`[16:12]`）：由 `IS` 选择立即数索引或 Scalar 寄存器索引             |
  | `vVal5`    | `areduce.rows.argmax` 与 `vreduce.argmax` 的 `f32` 值目的寄存器字段（`[16:12]`）    |
]

字段名后的数字表示位宽，如 `D5`、`dom2`、`cS3`、`uimm10`。R、M、Z 格式的 `funct3` 均位于 `[24:22]`，I 格式的 `funct3` 位于 `[25:23]`。R 格式中，单源或二操作数指令未使用的 `[21:12]` 必须为 0。

=== `major4` 分配 <major-opcodes>

#manual-table(
  columns: (1fr, 1fr, 2.2fr, 1.2fr),
  caption: [major4 指令族分配],
)[
  | `q`   | `major4`      | 指令族                  | 格式  |
  | ----- | ------------- | ----------------------- | ----- |
  | `00`  | `0000`        | `E_BIN`                 | R     |
  | `00`  | `0001`        | `E_BCAST`               | R     |
  | `00`  | `0010`        | `E_UNARY`               | R     |
  | `00`  | `0011`        | `E_FMA`                 | R     |
  | `00`  | `0100`        | `E_MASK`                | R     |
  | `00`  | `0101`        | `E_RED`                 | R     |
  | `00`  | `0110..1111`  | 保留                    | —     |
  | `01`  | `0000`        | `MEM`                   | M/R   |
  | `01`  | `0001`        | `FILL_IMM`              | I     |
  | `01`  | `0010`        | `REG_MOVE`              | R     |
  | `01`  | `0011`        | `ROW_LANE_MOVE`         | R     |
  | `01`  | `0100..1111`  | 保留                    | —     |
  | `10`  | `0000`        | `MMA`                   | R     |
  | `10`  | `0001`        | `DRAIN`                 | R     |
  | `10`  | `0010`        | `QNT`                   | R     |
  | `10`  | `0011`        | 保留（MXU / 量化扩展）  | —     |
  | `10`  | `0100`        | `CFG_SETI`              | I     |
  | `10`  | `0101`        | `CFG_REG`               | R     |
  | `10`  | `0110`        | `CFG_BIND`              | R     |
  | `10`  | `0111`        | `SYS`                   | Z     |
  | `10`  | `1000..1111`  | 保留                    | —     |
]

编码原则：
+ 所有 `reserved` / `rsv*` 字段必须为 0，非零组合为保留编码。
+ 寄存器与配置槽编号合法范围按类别决定：Tile / Vec32 / Scalar 为 `0..31`，Acc 为 `0..15`，MatAcc（`c`）为 `0..3`（`4..7` 预留），配置槽 `MC` / `VC` / `MD` 为 `0..7`；越界编号为保留编码。
+ 译码按 `q` → `major4` → `funct3` → `sel3` 分层。常用操作数字段位置全局固定（`D5` 在 `[6:2]`，第一源 / `xBase` 在 `[11:7]`，第二源 / 索引 / `vIdx` / `vCol` / `N5` 在 `[16:12]`），寄存器读取可在译码完成前开始。
+ `sel3` 高位优先放域选择（`dom2`）或配置池选择（`sel2`），变体位（`BX`、`IS`、`DIR`、`TF`、`BM`）固定占 `[25]`。

= 标量、同步与配置 <ctrl-cfg>

本章定义 NPU 同步与结束指令（`SYS`）以及共享配置池的写入与绑定指令（`CFG_SETI`、`CFG_REG`、`CFG_BIND`）。它们均位于 `q = 10`、`major4[31:30] = 01` 的标量前端控制子空间。

== 标量与同步 <scalar-sync>

标量指令集采用 RV64IM（`q = 11`）：标量算术、逻辑、比较、分支、跳转与标量访存按 RISC-V 规范执行，不在本手册重复定义。

#instruction-table(caption: [同步与结束指令])[
  | Instruction   | Format  | Operation                                 | Summary                             |
  | :-----------: | :-----: | ----------------------------------------- | ----------------------------------- |
  | `fence.mem`   | Z       | 等待此前所有内存读完成、所有内存写可见。  | 后续标量和 NPU 访存均须等待。       |
  | `fence.sa`    | Z       | 等待此前矩阵单元（`MMA`/`DRAIN`）完成。   | 后续矩阵单元操作与结果读取须等待。  |
  | `fence.all`   | Z       | 等待此前全部后端工作完成。                | 后续访存及后端操作均须等待。        |
  | `kernel.end`  | Z       | 报告 kernel 完成并进入 `DONE` 态。        | 隐含 `fence.all`。                  |
]

`SYS` 位于 `q = 10`、`major4 = 0111`，使用 Z 格式。`funct3[24:22]` 依次选择 `000`（`fence.mem`）、`001`（`fence.sa`）、`010`（`fence.all`）和 `011`（`kernel.end`），`100..111` 保留。`rsv3[27:25]` 与 `rsv20[21:2]` 必须为 0。

#rivet-encoding-figure(sys-schema, caption: [同步与结束格式 (SYS, Z)])

#example[
  设 `mc1` 配置为 $1 times 1$（`t0` 绑定 `mc1` 与 `md0`），`x1` 指向的字节初始为 `0x11`，`x2` 为 `0x22`：

  ```asm
  tload t0, 0(x1)
  fence.mem
  sb    x2, 0(x1)
  ```

  `t0` 的首元素读到 `0x11`，随后 `sb` 将该字节写为 `0x22`。若第一条改为 `tstore t0, 0(x1)`（`t0` 首元素为 `0x33`），`sb` 仍在 `tstore` 完成后写入，该字节最终为 `0x22`。
]

== 配置与绑定 <configuration>

共享配置池包含 `MC`（`mc0..mc7`）、`VC`（`vc0..vc7`）和 `MD`（`md0..md7`）。`mc0`、`vc0` 和 `md0` 为只读默认槽。保留编码（如槽号越界或非零保留位）在译码阶段触发 `ILLEGAL_INST`；合法编码且目的为 `0` 号槽的写指令作为空操作忽略，不修改状态也不校验写入值。

#instruction-table(
  columns: (1.5fr, 0.45fr, 2.2fr, 1.9fr),
  caption: [配置与绑定指令],
)[
  | Instruction    | Format  | Operation                            | Summary                                      |
  | :------------- | :-----: | ------------------------------------ | -------------------------------------------- |
  | `mc.seti`      | I       | `mc[K] = (imm16[5:0], imm16[11:6])`  | 立即数设置 2D 形状槽 `mcK`。                 |
  | `vc.seti`      | I       | `vc[K] = imm16[5:0]`                 | 立即数设置 1D 长度槽 `vcK`。                 |
  | `md.seti{.t}`  | I       | `md[K] = (zext(imm16), tf)`          | 立即数设置访存描述符 `mdK`（`.t` 置转置）。  |
  | `mc.setx`      | R       | `mc[K] = (x[xRows], x[xCols])`       | 从两个 Scalar 设置 `mcK` 行列数。            |
  | `vc.setx`      | R       | `vc[K] = x[xLen]`                    | 从 Scalar 设置 `vcK` 长度。                  |
  | `md.setx{.t}`  | R       | `md[K] = (x[xStride][31:0], tf)`     | 从 Scalar 设置 `mdK` 步长（`.t` 置转置）。   |
  | `bind.cfg`     | R       | `cfg_id[D..D+N] = K`                 | 将连续数据寄存器绑定到 `mcK` / `vcK`。       |
  | `bind.mem`     | R       | `md_id[D..D+N] = K`                  | 将连续数据寄存器绑定到 `mdK`。               |
]

配置与绑定指令位于 `q = 10`：`CFG_SETI`（`major4 = 0100`）使用 I 格式，`CFG_REG`（`major4 = 0101`）和 `CFG_BIND`（`major4 = 0110`）使用 R 格式。

#rivet-encoding-figure(
  cfg-seti-schema,
  caption: [立即数写配置槽格式 (CFG_SETI, I)],
)

#rivet-encoding-figure(cfg-reg-schema, caption: [配置槽写入格式 (CFG_REG, R)])

#rivet-encoding-figure(cfg-bind-schema, caption: [配置绑定格式 (CFG_BIND, R)])

=== 立即数配置（`CFG_SETI`） <cfg-seti>

```asm
mc.seti    mcK, rows, cols
vc.seti    vcK, len
md.seti    mdK, stride
md.seti.t  mdK, stride
```

各配置组的 `imm16[22:7]` 子字段布局如下：
- `mc.seti`（`sel2 = 00`，`funct3 = 000`）：`imm16[5:0]` 为 `rows`，`imm16[11:6]` 为 `cols`，`imm16[15:12]` 须为 0（非零为保留编码）。
- `vc.seti`（`sel2 = 01`，`funct3 = 000`）：`imm16[5:0]` 为 `len`，`imm16[15:6]` 须为 0（非零为保留编码）。
- `md.seti` / `md.seti.t`（`sel2 = 10`）：将 `imm16` 零扩展到 32-bit 无符号整数（$[0, 65535]$）写入 `stride_bytes`，同时分别将 `tf` 置 `0`（`funct3 = 000`）或 `1`（`funct3 = 001`）。

写入槽 `1..7` 时，`mc.seti` / `vc.seti` 要求 `rows`、`cols`、`len` 在 $[1, 32]$ 内，否则触发 `CFG_VALUE_ERR`。

=== 标量写配置槽（`CFG_REG`） <cfg-reg>

```asm
mc.setx    mcK, xRows, xCols
vc.setx    vcK, xLen
md.setx    mdK, xStride
md.setx.t  mdK, xStride
```

- `mc.setx` / `vc.setx`：校验 `x[xRows]`、`x[xCols]`、`x[xLen]` 须在 $[1, 32]$ 内（完整 64-bit 值校验），越界触发 `CFG_VALUE_ERR`。
- `md.setx` / `md.setx.t`：校验 `x[xStride]` 可由无符号 32-bit 表示（`x[xStride][63:32] == 0`），否则触发 `CFG_VALUE_ERR`；通过后写入低 32 bit 并将 `tf` 置 `0`（`TF = 0`）或 `1`（`TF = 1`）。

`funct3 = 000` 选择 `setx`，`funct3 = 001..111` 保留。

=== 寄存器绑定（`CFG_BIND`） <cfg-bind>

```asm
bind.cfg  {t,a}D,   mcK[, N]
bind.cfg  vD,       vcK[, N]
bind.mem  {t,a,v}D, mdK[, N]
```

`bind.cfg` 与 `bind.mem` 将从 `D` 开始、偏移 `0..N` 的连续数据寄存器 `D .. D + N` 绑定到共享槽 `K`（$0 <= K <= 7$）；省略 `N` 时默认为 `0`（仅绑定单个寄存器 `D`）。若 `D + N` 超出该数据域寄存器上限，视为保留编码（`ILLEGAL_INST`）。`funct3 = 001..111` 保留。

#example[
  配置一块 $16 times 32$ 的行主序矩阵视图（步长存放在 `xStride`），并将 `t0..t3` 绑定到该视图：

  ```asm
  mc.seti   mc1, 16, 32
  md.setx   md1, xStride
  bind.cfg  t0, mc1, 3      # t0..t3 -> mc1 (16x32)
  bind.mem  t0, md1, 3      # t0..t3 -> md1 (stride = xStride)
  ```
]

= 地址与访存 <memory>

NPU 访存指令由标量寄存器 `xBase` 提供内存基址，结合数据寄存器绑定的 `MC`/`VC`（有效区域）和 `MD`（无符号步长与转置）执行访存。访存指令不修改 `xBase` 与绑定描述符。标量访存由 RV64IM 执行，两者之间的内存序见 @memory-model。

#instruction-table(
  columns: (1.5fr, 0.5fr, 2.5fr, 2.1fr),
  caption: [地址与访存指令],
)[
  | Instruction     | Format  | Operation                    | Summary                                                     |
  | :-------------- | :-----: | ---------------------------- | ----------------------------------------------------------- |
  | `{t,a}load`     | M       | D[i,j] = memory[addr(i,j)]   | 以 `xBase + offset` 与绑定 `MD` 加载 Tile / Acc 有效区域。  |
  | `{t,a}store`    | M       | memory[addr(i,j)] = S[i,j]   | 将 Tile / Acc 有效区域写回内存。                            |
  | `vload`         | M       | D[j] = memory[addr(j)]       | 以 `xBase + offset` 与绑定 `MD` 加载 Vec32 有效区域。       |
  | `vstore`        | M       | memory[addr(j)] = S[j]       | 将 Vec32 有效区域写回内存。                                 |
  | `tload.gather`  | R       | D[i,j] = memory[gaddr(i,j)]  | 以 Vec32 索引向量 gather 加载到 Tile 行。                   |
  | `vload.gather`  | R       | D[j] = memory[gaddr(j)]      | 以 Vec32 索引向量 gather 加载到 Vec32。                     |
]

`MEM` 位于 `q = 01`、`major4 = 0000`，`sel3 = {dom2, 0}`。`funct3 = 000` 为整块 load，`001` 为整块 store，均使用 M 格式；`010` 为 gather load，使用 R 格式且仅支持 Tile（`dom2 = 00`）和 Vec32（`dom2 = 11`）；`011..111` 保留。两种格式均将 `xBase5` 放在 `[11:7]`，数据寄存器放在 `[6:2]`。

#rivet-encoding-figure(mem-block-schema, caption: [整块访存格式 (MEM, M)])

#rivet-encoding-figure(mem-gather-schema, caption: [Gather 访存格式 (MEM, R)])

== 矩阵与向量整块访存 <mem-block>

```asm
tload   tD, offset(xBase)
tstore  tS, offset(xBase)

aload   aD, offset(xBase)
astore  aS, offset(xBase)

vload   vD, offset(xBase)
vstore  vS, offset(xBase)
```

整块访存的有效基址定义为：

$ "eff_addr" = x["xBase"] + ("zext"("uimm10") << "shift") $

`uimm10[21:12]` 为范围 $[0, 1023]$ 的无符号立即数，移位量 `shift` 由数据域决定：

#manual-table(
  columns: (0.8fr, 0.6fr, 1.35fr, 1.7fr, 1.75fr),
  caption: [整块访存按域缩放偏移规则],
)[
  | 数据域  | `dom2`  | 缩放系数             | 字节偏移范围     | 汇编示例                 |
  | ------- | :-----: | :------------------: | ---------------- | ------------------------ |
  | Tile    | `00`    | `× 32 B`（`<< 5`）   | `[0, 32736]` B   | `tload t1, 1024(xW)`     |
  | Acc     | `01`    | `× 128 B`（`<< 7`）  | `[0, 130944]` B  | `astore a0, 4096(xOut)`  |
  | Vec32   | `11`    | `× 4 B`（`<< 2`）    | `[0, 4092]` B    | `vload v1, 128(xS)`      |
]

汇编操作数 `offset` 为字节偏移量，须落在上表范围内且为缩放系数的整数倍，编码为 `uimm10 = offset >> shift`；零偏移可写作 `0(xBase)` 或 `(xBase)`。从同一基址可寻址连续 32 个满尺寸块的起点（Tile 1 KiB、Acc 4 KiB、Vec32 128 B）。`MD.stride_bytes` 为无符号 32-bit 步长，用于计算块内元素地址。

矩阵整块 load / store 遍历有效区域 `rows × cols`：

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

向量整块 load / store 遍历有效 lane：

```text
load:
    for 0 <= j < len(D):
        D[j] ← memory[addr(j)]

store:
    for 0 <= j < len(S):
        memory[addr(j)] ← S[j]
```

`Acc` 和 `Vec32` 访存要求绑定 `MD.tf == 0`，否则触发 `CFG_USAGE_ERR`；元素地址须按元素宽自然对齐（`Acc`/`Vec32` 4 字节对齐），否则触发 `NPU_MEM_MISALIGN`。

=== 转置 <transpose>

绑定 `MD` 的 `tf = 1` 仅对块 `Tile` 访存（`tload` / `tstore`）合法，交换访存坐标：

```text
load:  tD[i,j] ← memory[addr(j,i)]
store: memory[addr(j,i)] ← tS[i,j]
```

转置访问在内存中覆盖 `cols(t)` 行，每行连续访问 `rows(t)` 字节。

== Gather 加载 <mem-gather>

```asm
tload.gather  tD, (xBase), vIdx
vload.gather  vD, (xBase), vIdx
```

`vIdx` 为 `Vec32` 索引向量，每个有效 lane 按无符号 32-bit（`u32`）解释；绑定 `MD.stride_bytes` 按无符号 32-bit（`u32`）解释，且要求 `MD.tf == 0`（否则触发 `CFG_USAGE_ERR`）。

gather 要求索引向量有效长度不少于本次访存条目数，否则触发 `CFG_USAGE_ERR`：
- `tload.gather`：要求 $op("len")("vIdx") >= op("rows")("tD")$。
- `vload.gather`：要求 $op("len")("vIdx") >= op("len")("vD")$。

`tload.gather` 的元素地址按 64-bit 无符号算术计算：

$
  op("gaddr")(i,j) = x["xBase"] + "zext64"("vIdx"[i]) dot "zext64"("stride_bytes") + j
$

```text
for 0 <= i < rows(tD):
    for 0 <= j < cols(tD):
        tD[i,j] ← memory[gaddr(i,j)]
```

`vload.gather` 的元素地址按 64-bit 无符号算术计算：

$
  op("gaddr")(j) = x["xBase"] + "zext64"("vIdx"[j]) dot "zext64"("stride_bytes")
$

```text
for 0 <= j < len(vD):
    vD[j] ← memory[gaddr(j)]
```

#example[
  *Embedding 查表*：`v1` 保存 32 个 `u32` token ID（绑定默认 `vc0`），`xEmb` 与 `xScl` 分别指向 embedding 表与行 scale 表基址：

  ```asm
  vload        v1, 0(xIds)           # md0: stride = 4B，连续加载 32 个 token ID
  tload.gather t0, (xEmb), v1        # md1: stride = hidden_dim
  vload.gather v2, (xScl), v1        # md0: stride = 4B
  ```
]

= 填充与搬运 <data-movement>

本章定义 Acc 与 Vec32 的填充、复制、行搬运、lane 搬运及广播指令，均位于 `q = 01`（`major4 = 0001..0011`）。`fill` 将 BF16 立即数扩展为 `f32` 位模式，其余指令按原始 32-bit 位模式搬运数据。

#instruction-table(caption: [填充与搬运指令])[
  | Instruction     | Format  | Operation                | Summary                                                 |
  | :-------------: | :-----: | ------------------------ | ------------------------------------------------------- |
  | `{a,v}fill`     | I       | D[p] = bf16_to_f32(imm)  | 将 BF16 立即数扩展为 `f32` 填入 Acc / Vec32 有效区域。  |
  | `{a,v}fillx`    | R       | D[p] = xS                | 用 Scalar 低 32 bit 原始位模式填充有效区域。            |
  | `{a,v}copy`     | R       | D[p] = S[p]              | 复制同域 Acc 或 Vec32 的有效数据。                      |
  | `ainsert.row`   | R       | D[rd,j] = S[j]           | 将 Vec32 写入 Acc 的指定行。                            |
  | `aextract.row`  | R       | D[j] = S[rs,j]           | 从 Acc 指定行提取到 Vec32。                             |
  | `vinsert`       | R       | D[lane] = xS             | 将 Scalar 低 32 bit 写入 Vec32 的指定 lane。            |
  | `vbroadcast`    | R       | D[j] = S[lane]           | 将源 Vec32 的指定 lane 广播到目的有效区域。             |
]

`FILL_IMM`（`major4 = 0001`）使用 I 格式，`funct3[25:23] = 000`（`001..111` 保留）；`REG_MOVE`（`major4 = 0010`）使用 R 格式，`funct3 = 000` 为 `fillx`、`001` 为 `copy`（`010..111` 保留），`[21:12]` 必须为 0。两者的 `dom2` 取 `01`（Acc）或 `11`（Vec32），`00`/`10` 保留。

#rivet-encoding-figure(
  fill-instr-schema,
  caption: [立即数填充格式 (FILL_IMM, I)],
)

#rivet-encoding-figure(
  reg-move-schema,
  caption: [寄存器填充与复制格式 (REG_MOVE, R)],
)

行搬运与 lane 操作共用 `ROW_LANE_MOVE`（`major4 = 0011`，R 格式）；`[27:26]` 和 `[21:17]` 必须为 0，`IS` 选择索引来源，`funct3 = 100..111` 保留。

#rivet-encoding-figure(
  row-lane-move-schema,
  caption: [行搬运与 lane 操作格式 (ROW_LANE_MOVE, R)],
)

#manual-table(
  columns: (0.6fr, 2.3fr, 0.8fr, 0.8fr, 1fr),
  caption: [ROW_LANE_MOVE 的操作编码],
)[
  | `funct3`  | 指令                       | D5     | S5      | index5     |
  | --------- | -------------------------- | ------ | ------- | ---------- |
  | `000`     | `ainsert.row aD[rd], vS`   | Acc    | Vec32   | 目的行     |
  | `001`     | `aextract.row vD, aS[rs]`  | Vec32  | Acc     | 源行       |
  | `010`     | `vinsert vD[lane], xS`     | Vec32  | Scalar  | 目的 lane  |
  | `011`     | `vbroadcast vD, vS[lane]`  | Vec32  | Vec32   | 源 lane    |
]

索引越界（`rd >= rows(aD)`、`rs >= rows(aS)`、`lane >= len(v)`）触发 `CFG_USAGE_ERR`。

== 填充指令 <fill-instr>

```asm
{a,v}fill   D, imm
{a,v}fillx  D, xS
```

- `{a,v}fill`：`imm16` 按 BF16 位模式解释，零扩展后左移 16 bit 得到 `f32`（`zext(imm16) << 16`），常用浮点常数（$plus.minus 0$、$plus.minus 1$、$plus.minus 0.5$、$plus.minus infinity$ 等）均可精确表示。
- `{a,v}fillx`：截取 `x[xS]` 低 32 bit 写入目标有效区域。

```text
matrix:
    for 0 <= i < rows(D):
        for 0 <= j < cols(D):
            D[i,j] ← value

vector:
    for 0 <= j < len(D):
        D[j] ← value
```

== 复制指令 <copy-instr>

```asm
{a,v}copy D, S
```

`copy` 按位复制同域源寄存器的有效元素到目的有效区域，要求源与目的有效形状相同（否则触发 `CFG_USAGE_ERR`），目的有效区域之外的物理位置保持不变。

```text
matrix:
    for 0 <= i < rows(D):
        for 0 <= j < cols(D):
            D[i,j] ← S[i,j]

vector:
    for 0 <= j < len(D):
        D[j] ← S[j]
```

#example[
  将 `a0` 和 `a1` 绑定到同一形状槽，再把 `a0` 的有效元素复制到 `a1`：

  ```asm
  bind.cfg a0, mc1, 1
  acopy    a1, a0
  ```
]

== Acc 和 Vec32 的行搬运 <row-move-acc>

```asm
ainsert.row  aD[rd], vS
aextract.row vD,     aS[rs]
```

在 Vec32 与 Acc 指定行之间按位搬运数据，要求 `len(v) == cols(a)` 且行号在有效行数内（否则触发 `CFG_USAGE_ERR`）。

```text
ainsert.row:
    for 0 <= j < cols(aD):
        aD[rd,j] ← vS[j]

aextract.row:
    for 0 <= j < cols(aS):
        vD[j] ← aS[rs,j]
```

`ainsert.row` 仅修改目标 Acc 的第 `rd` 行，`aextract.row` 仅写入 `vD` 的有效 lane，其余位置保持原值。

== Vec32 lane 操作 <lane-move>

```asm
vinsert    D[lane], xS
vbroadcast D, S[lane]
```

`vinsert` 将 Scalar 低 32 bit 写入 Vec32 的指定 lane，`vbroadcast` 将源 Vec32 的指定 lane 广播到目的有效区域。`lane` 可由立即数或 Scalar 寄存器提供，越界触发 `CFG_USAGE_ERR`。

```text
vinsert:
    D[lane] ← x[xS][31:0]

vbroadcast:
    for 0 <= j < len(D):
        D[j] ← S[lane]
```

= 矩阵乘、流出与量化 <matrix>

本章定义位于 `q = 10`、`major4[31:30] = 00` 子空间的矩阵与量化指令：`i8` 矩阵乘与点积（`MMA`）、`MatAcc` 累加器流出（`DRAIN`）以及 Acc 与 Tile 之间的按行量化 / 反量化（`QNT`）。

#instruction-table(
  columns: (1.5fr, 0.45fr, 2.5fr, 1.9fr),
  caption: [矩阵乘、流出与量化指令],
)[
  | Instruction          | Format  | Operation                                                            | Summary                                             |
  | :------------------: | :-----: | -------------------------------------------------------------------- | --------------------------------------------------- |
  | `mma.nt.zero`        | R       | $"cD"[m,n] = sum_k "tA"[m,k] times "tB"[n,k]$                        | `i8` 矩阵乘，写入 `i32` `cD` 并锁存形状 $(M, N)$。  |
  | `mma.nt.acc`         | R       | $"cD"[m,n] += sum_k "tA"[m,k] times "tB"[n,k]$                       | `i8` 矩阵乘，累加到已初始化的 `cD`。                |
  | `vmma.nt.zero`       | R       | $"cD"[0,n] = sum_k "tA"[r,k] times "tB"[n,k]$                        | Tile 行点积，写入 `cD` 并锁存形状 $(1, N)$。        |
  | `vmma.nt.acc`        | R       | $"cD"[0,n] += sum_k "tA"[r,k] times "tB"[n,k]$                       | Tile 行点积，累加到已初始化的 `cD`。                |
  | `adrain`             | R       | $"aD"[i,j] = op("f32")("cS"[i,j]) times "vRow"[i] times "vCol"[j]$   | 将 `cS` 反量化为 `f32` 写入 `Acc`。                 |
  | `adrain.add`         | R       | $"aD"[i,j] += op("f32")("cS"[i,j]) times "vRow"[i] times "vCol"[j]$  | 将 `cS` 反量化为 `f32` 并累加到 `Acc`。             |
  | `adrain.f32`         | R       | $"aD"[i,j] = op("f32")("cS"[i,j])$                                   | 将 `cS` 无 scale 转为 `f32` 写入 `Acc`。            |
  | `vdrain`             | R       | $"vD"[j] = op("f32")("cS"[0,j]) times "xRow" times "vCol"[j]$        | 将 1 行 `cS` 反量化为 `f32` 写入 `Vec32`。          |
  | `vdrain.add`         | R       | $"vD"[j] += op("f32")("cS"[0,j]) times "xRow" times "vCol"[j]$       | 将 1 行 `cS` 反量化为 `f32` 并累加到 `Vec32`。      |
  | `vdrain.f32`         | R       | $"vD"[j] = op("f32")("cS"[0,j])$                                     | 将 1 行 `cS` 无 scale 转为 `f32` 写入 `Vec32`。     |
  | `aquant.rows.q8s32`  | R       | $"tD"[i,j] = op("quant_q8s32")("aS"[i,j], "vScale"[i])$              | 用每行 Vec32 scale 将 Acc 量化为 `q8s32` Tile。     |
  | `tdequant.rows.f32`  | R       | $"aD"[i,j] = op("f32")("tS"[i,j]) times "vScale"[i]$                 | 用每行 Vec32 scale 将 Tile 反量化为 `f32` Acc。     |
]

== 矩阵乘与点积（`MMA`）

`MMA` 位于 `q = 10`、`major4 = 0000`，使用 R 格式。`fmt3[27:25] = 000` 选择 `i8` 输入，其余保留。

#rivet-encoding-figure(mma-schema, caption: [矩阵乘与点积格式 (MMA, R)])

#manual-table(
  columns: (0.9fr, 0.9fr, 3.5fr),
  caption: [矩阵乘与点积操作数],
)[
  | 操作数     | 数据域  | 作用                                              |
  | ---------- | ------- | ------------------------------------------------- |
  | `tA`       | Tile    | MMA 的左操作数（`i8`），形状 $M times K$          |
  | `tA[row]`  | Tile    | VMMA 的 Tile 行输入（`i8`），形状 $1 times K$     |
  | `tB`       | Tile    | MMA 或 VMMA 的右操作数（`i8`），形状 $N times K$  |
  | `cD`       | MatAcc  | 目的与累加逻辑寄存器 `c0..c3`（`4..7` 保留扩展）  |
]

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
  矩阵乘 `nt` 形式计算 $A_(M times K) (B_(N times K))^top -> D_(M times N)$：右操作数 `tB` 以 $N times K$ 存放在 Tile 中，每一行对应一个输出通道的 $K$ 维权重向量。
]

=== `mma.nt.zero` 和 `mma.nt.acc` <matrix-mma>

```asm
mma.nt.zero cD, tA, tB
mma.nt.acc  cD, tA, tB
```

要求 $op("cols")("tA") = op("cols")("tB") = K$，否则触发 `CFG_USAGE_ERR`。令 $M = op("rows")("tA")$、$N = op("rows")("tB")$。

- `mma.nt.zero`：将 `cD` 置为 `valid = 1`，锁存 `rows(cD) = M`、`cols(cD) = N`，并覆写乘积结果。
- `mma.nt.acc`：要求 `valid(cD) == 1` 且 `rows(cD) == M`、`cols(cD) == N`（否则触发 `CFG_USAGE_ERR`），将乘积按 32-bit 回绕（`wrap32`）累加到 `cD`。

```text
for 0 <= i < M:
    for 0 <= j < N:
        partial ← 0
        for 0 <= k < K:
            partial ← partial + sext(tA[i,k]) × sext(tB[j,k])
        if zero:
            cD[i,j] ← partial
        else:
            cD[i,j] ← wrap32(cD[i,j] + partial)
```

`c0..c3` 相互独立，软件可对单个 `cD` 沿 $K$ 维连续累加，也可在多个 `c` 槽之间交错累加。

=== `vmma.nt.zero` 和 `vmma.nt.acc` <matrix-vmma-nt>

```asm
vmma.nt.zero cD, tA[row], tB
vmma.nt.acc  cD, tA[row], tB
```

左操作数为 `tA` 的第 `row` 行（5-bit 立即数，要求 `row < rows(tA)`），且要求 $op("cols")("tA") = op("cols")("tB") = K$，令 $N = op("rows")("tB")$。

- `vmma.nt.zero`：置 `valid(cD) = 1`，锁存 `rows(cD) = 1`、`cols(cD) = N`，写入第 0 行结果。
- `vmma.nt.acc`：要求 `valid(cD) == 1` 且 `rows(cD) == 1`、`cols(cD) == N`，否则触发 `CFG_USAGE_ERR`。

```text
for 0 <= j < N:
    partial ← 0
    for 0 <= k < K:
        partial ← partial + sext(tA[row,k]) × sext(tB[j,k])
    if zero:
        cD[0,j] ← partial
    else:
        cD[0,j] ← wrap32(cD[0,j] + partial)
```

== 累加器流出（`DRAIN`） <matrix-drain>

`DRAIN` 位于 `q = 10`、`major4 = 0001`，使用 R 格式。它读取 `MatAcc` 寄存器 `cS`（`c0..c3`）中的 `i32` 累加结果，经反量化或无 scale 转换得到 `f32`，写入 `Acc`（`MV = 0`）或 `Vec32`（`MV = 1`）。流出操作不改变 `cS` 的数据与有效状态。

#rivet-encoding-figure(drain-schema, caption: [累加器流出格式 (DRAIN, R)])

```asm
adrain      aD, cS, vRow, vCol
adrain.add  aD, cS, vRow, vCol
adrain.f32  aD, cS

vdrain      vD, cS, xRow, vCol
vdrain.add  vD, cS, xRow, vCol
vdrain.f32  vD, cS
```

形状与状态校验（不满足时触发 `CFG_USAGE_ERR`）：
- 均要求 `valid(cS) == 1`。
- `adrain*`（`MV = 0`）：要求 `rows(aD) == rows(cS)`、`cols(aD) == cols(cS)`；`adrain` 与 `adrain.add` 还要求 `len(vRow) == rows(cS)`、`len(vCol) == cols(cS)`。
- `vdrain*`（`MV = 1`）：要求 `rows(cS) == 1`、`len(vD) == cols(cS)`；`vdrain` 与 `vdrain.add` 还要求 `len(vCol) == cols(cS)`（行 scale 取 `x[xRow]` 低 32 bit `f32` 位模式）。

`funct3 = 011..111` 保留，合法编码语义如下：
- `adrain`（`funct3 = 000`）/ `adrain.add`（`funct3 = 001`）：先转 `f32`，依次乘 `vRow` 与 `vCol`（两次乘法分别 RNE 舍入）；`.add` 再按 `f32` RNE 累加至 `aD` 原值：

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

- `vdrain`（`funct3 = 000`）/ `vdrain.add`（`funct3 = 001`）：行 scale 取 `sRow = decode_scalar(xRow)`，`.add` 将结果按 `f32` RNE 累加至 `vD` 原值：

```text
for 0 <= j < len(vD):
    t   ← round_f32(f32(cS[0,j]) × sRow)
    val ← round_f32(t × vCol[j])
    if add:
        vD[j] ← round_f32(vD[j] + val)
    else:
        vD[j] ← val
```

- `adrain.f32` / `vdrain.f32`（`funct3 = 010`）：无 scale 转为 `f32`（`round_f32(f32(cS[...]))`），编码中 `Row5 = 0`、`vCol5 = 0`。

#example[
  跨 $K$ 分组量化时，交替使用 `c0`、`c1` 与 `adrain.add` 将各组反量化结果直接累加到同一 `f32` 目标寄存器 `a0`：

  ```asm
  # Group 0 -> c0，覆写初始化 a0
  mma.nt.zero  c0, tA0, tB0
  mma.nt.acc   c0, tA1, tB1
  adrain       a0, c0, vRow0, vCol0

  # Group 1 -> c1，累加到 a0
  mma.nt.zero  c1, tA2, tB2
  mma.nt.acc   c1, tA3, tB3
  adrain.add   a0, c1, vRow1, vCol1
  ```
]

== 矩阵量化与反量化（`QNT`） <quantization>

`QNT` 位于 `q = 10`、`major4 = 0010`，使用 R 格式（`[21:17]` 必须为 0）。`qf3[27:25] = 000` 选择 `q8s32`，`funct3[24:22]` 选择量化（`000`）或反量化（`001`），其余编码保留。

=== `QNT` 编码 <quantization-qnt>

#rivet-encoding-figure(qnt-schema, caption: [量化与反量化格式 (QNT, R)])

#manual-table(
  columns: (0.6fr, 1.8fr, 0.8fr, 0.8fr, 0.9fr),
  caption: [QNT 操作编码],
)[
  | `funct3`  | 指令                 | vScl5                    | S5    | D5    |
  | --------- | -------------------- | ------------------------ | ----- | ----- |
  | `000`     | `aquant.rows.q8s32`  | 行 scale（Vec32 `f32`）  | Acc   | Tile  |
  | `001`     | `tdequant.rows.f32`  | 行 scale（Vec32 `f32`）  | Tile  | Acc   |
]

=== 语义定义 <quantization-quant>

```asm
aquant.rows.q8s32 tD, aS, vScale
tdequant.rows.f32 aD, tS, vScale
```

`aquant.rows.q8s32` 将 `aS` 按 `f32` 解释，用每行 scale `vScale[i]` 量化为 `i8` 写入 `tD[i,:]`；`tdequant.rows.f32` 将 `tS` 按 `i8` 解释，按行反量化为 `f32` 写入 `aD[i,:]`。两者均要求目的与源有效行列数一致，且 `len(vScale) == rows(S)`（否则触发 `CFG_USAGE_ERR`）。

`q8s32` 对第 $i$ 行的有效元素 $x_j$（令 $s = "vScale"[i]$）定义为：

$ q_j = op("sat_rne")(op("div_f32")(x_j, s)) $

先按 IEEE 754 `f32` 除法（RNE 舍入）求商，再经 `sat_rne` 按 RNE 舍入到整数并饱和到 $[-127, 127]$：
- 若商为 NaN（包括 $0 \/ 0$ 及任一输入为 NaN），$q_j = 0$；
- 若商为 $plus.minus infinity$（例如非零有限数除以 $plus.minus 0$），按符号饱和到 $+127$ 或 $-127$。

`tdequant.rows.f32` 计算（RNE 舍入）：

$ "aD"[i,j] = op("round")_("f32")(op("f32")("tS"[i,j]) times "vScale"[i]) $

= 逐元素运算、广播与掩码 <elementwise>

本章定义 VPU 引擎（`q = 00`，`major4 = 0000..0100`）中的 `f32` 二元逐元素运算、向量广播、一元与近似特殊函数、融合乘加以及掩码填充指令。

所有指令仅写入目的寄存器有效区域（由绑定的 `MC` 或 `VC` 决定），有效区域之外保持原值。同域操作数须有效形状一致，否则触发 `CFG_USAGE_ERR`。算术助记符中的 `.f32` 后缀默认省略（亦可显式书写）。通用 `f32` 舍入与 NaN 规则见 @numeric-rules。

== 二元逐元素运算（`E_BIN`） <elementwise-ops>

`E_BIN` 位于 `q = 00`、`major4 = 0000`，使用 R 格式。`dom2` 取 `01`（Acc）或 `11`（Vec32），`00`/`10` 保留；`BX` 选择第二源为同域寄存器（`0`）或 Scalar 寄存器（`1`，低 32 bit 按 `f32` 解释）；`rsv5[21:17]` 必须为 0。

#rivet-encoding-figure(e-bin-schema, caption: [普通二元操作格式 (E_BIN, R)])

下表列出 `E_BIN` 的 `funct3[24:22]` 编码。`E_BCAST` 复用其中 `000..010` 码点，`011..111` 保留。

#manual-table(
  columns: (1fr, 2fr),
  caption: [二元操作编码 (E_BIN)],
)[
  | `funct3`    | `f32` 操作  |
  | ----------- | ----------- |
  | `000`       | `add`       |
  | `001`       | `sub`       |
  | `010`       | `mul`       |
  | `011`       | `min`       |
  | `100`       | `max`       |
  | `101..111`  | 保留        |
]

#instruction-table(caption: [Acc / Vec32 二元逐元素指令])[
  | Instruction     | Format  | Operation               | Summary                   |
  | :-------------: | :-----: | ----------------------- | ------------------------- |
  | `{a,v}add{,x}`  | R       | D[p] = A[p] + B/xS      | 逐元素加法。              |
  | `{a,v}sub{,x}`  | R       | D[p] = A[p] - B/xS      | 逐元素减法。              |
  | `{a,v}mul{,x}`  | R       | D[p] = A[p] × B/xS      | 逐元素乘法。              |
  | `{a,v}min{,x}`  | R       | D[p] = min(A[p], B/xS)  | 逐元素取小（`minNum`）。  |
  | `{a,v}max{,x}`  | R       | D[p] = max(A[p], B/xS)  | 逐元素取大（`maxNum`）。  |
]

```asm
aop{.f32}   aD, aA, aB
aopx{.f32}  aD, aA, xS
vop{.f32}   vD, vA, vB
vopx{.f32}  vD, vA, xS
```

```text
matrix:
    for 0 <= i < rows(D):
        for 0 <= j < cols(D):
            D[i,j] ← op(A[i,j], B[i,j])

vector:
    for 0 <= j < len(D):
        D[j] ← op(A[j], B[j])

scalar (opx):
    value ← decode_scalar(xS)
    D[p]  ← op(A[p], value)
```

== 向量广播（`E_BCAST`） <elementwise-bcast>

`E_BCAST` 位于 `q = 00`、`major4 = 0001`，使用 R 格式。`[27:26]` 与 `rsv5[21:17]` 必须为 0，`DIR` 选择按行（`0`）或按列（`1`），`funct3` 选择 `add`（`000`）、`sub`（`001`）或 `mul`（`010`），`011..111` 保留。

目的 `aD` 与源 `aA` 均为 Acc 且有效形状相同，向量源 `vS` 为 Vec32：`.byrow` 要求 `len(vS) == rows(aD)`，`.bycol` 要求 `len(vS) == cols(aD)`（不满足触发 `CFG_USAGE_ERR`）。

#rivet-encoding-figure(e-bcast-schema, caption: [向量广播格式 (E_BCAST, R)])

=== 按行广播

```asm
aopv.byrow aD, aA, vS
```

#instruction-table(
  columns: (1.2fr, 0.5fr, 2fr, 2fr),
  caption: [向量按行广播指令],
)[
  | Instruction    | Format  | Operation               | Summary             |
  | :------------: | :-----: | ----------------------- | ------------------- |
  | `aaddv.byrow`  | R       | D[i,j] = A[i,j] + S[i]  | 向量按行广播加法。  |
  | `asubv.byrow`  | R       | D[i,j] = A[i,j] - S[i]  | 向量按行广播减法。  |
  | `amulv.byrow`  | R       | D[i,j] = A[i,j] × S[i]  | 向量按行广播乘法。  |
]

```text
for 0 <= i < rows(D):
    for 0 <= j < cols(D):
        D[i,j] ← op(A[i,j], S[i])
```

=== 按列广播

```asm
aopv.bycol aD, aA, vS
```

#instruction-table(
  columns: (1.2fr, 0.5fr, 2fr, 2fr),
  caption: [向量按列广播指令],
)[
  | Instruction    | Format  | Operation               | Summary             |
  | :------------: | :-----: | ----------------------- | ------------------- |
  | `aaddv.bycol`  | R       | D[i,j] = A[i,j] + S[j]  | 向量按列广播加法。  |
  | `asubv.bycol`  | R       | D[i,j] = A[i,j] - S[j]  | 向量按列广播减法。  |
  | `amulv.bycol`  | R       | D[i,j] = A[i,j] × S[j]  | 向量按列广播乘法。  |
]

```text
for 0 <= i < rows(D):
    for 0 <= j < cols(D):
        D[i,j] ← op(A[i,j], S[j])
```

== 一元操作与近似特殊函数（`E_UNARY`） <elementwise-approx>

`E_UNARY` 位于 `q = 00`、`major4 = 0010`，使用 R 格式。`dom2` 取 `01`（Acc）或 `11`（Vec32），`[25]` 与 `rsv10[21:12]` 必须为 0。`funct3` 依次编码 `000`（`abs`）、`001`（`neg`）、`010`（`exp2.approx`）、`011`（`rcp.approx`）、`100`（`rsqrt.approx`），`101..111` 保留。

#rivet-encoding-figure(
  e-unary-schema,
  caption: [一元操作与特殊函数格式 (E_UNARY, R)],
)

#instruction-table(
  columns: (1.3fr, 0.45fr, 2fr, 2fr),
  caption: [一元操作与近似特殊函数指令],
)[
  | Instruction          | Format  | Operation                  | Summary                       |
  | :------------------: | :-----: | -------------------------- | ----------------------------- |
  | `{a,v}abs`           | R       | D[p] = abs(S[p])           | 逐元素绝对值（清零符号位）。  |
  | `{a,v}neg`           | R       | D[p] = -S[p]               | 逐元素取负（翻转符号位）。    |
  | `{a,v}exp2.approx`   | R       | D[p] = exp2_approx(S[p])   | 逐元素计算 2 的幂。           |
  | `{a,v}rcp.approx`    | R       | D[p] = rcp_approx(S[p])    | 逐元素计算倒数。              |
  | `{a,v}rsqrt.approx`  | R       | D[p] = rsqrt_approx(S[p])  | 逐元素计算倒数平方根。        |
]

```asm
{a,v}abs            D, S
{a,v}neg            D, S
{a,v}exp2.approx    D, S
{a,v}rcp.approx     D, S
{a,v}rsqrt.approx   D, S
```

近似函数数学定义为 $"exp2_approx"(x) = 2^x$、$"rcp_approx"(x) = 1 \/ x$、$"rsqrt_approx"(x) = 1 \/ sqrt(x)$，遵循以下精度与边界规则：

- *精度*：数学结果为有限非零值时，相对误差不超过 $2^(-10)$；不要求正确舍入，也不要求不同实现间逐位一致。
- *确定性*：同一实现上，相同输入产生相同结果。
- *非正规数*：实现可将非正规输入或结果冲刷为零（FTZ，保留符号）；数学结果为零或落入非正规范围时结果可为 $plus.minus 0$，相对误差界不适用。
- *上溢*：`exp2_approx` 结果上溢时返回 $+infinity$。
- *特殊值*：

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

== 融合乘加（`E_FMA`） <elementwise-fma>

`E_FMA` 位于 `q = 00`、`major4 = 0011`，使用 R 格式。`dom2` 取 `01`（Acc）或 `11`（Vec32），`[25]` 必须为 0，`funct3 = 000` 为 `fmadd`（`001..111` 保留），`C5[21:17]` 指定加数 `C`。

#rivet-encoding-figure(e-fma-schema, caption: [融合乘加格式 (E_FMA, R)])

#instruction-table(
  columns: (1fr, 0.5fr, 2fr, 2fr),
  caption: [融合乘加指令],
)[
  | Instruction   | Format  | Operation                     | Summary                                      |
  | :-----------: | :-----: | ----------------------------- | -------------------------------------------- |
  | `{a,v}fmadd`  | R       | D[p] = fma(A[p], B[p], C[p])  | Acc / Vec32 融合乘加，单次 `f32` RNE 舍入。  |
]

```asm
afmadd aD, aA, aB, aC
vfmadd vD, vA, vB, vC
```

数学定义为单次融合舍入：

$ D_p = op("round")_("f32")(A_p B_p + C_p) $

#warning[
  `fma(A, B, C)` 与先 `mul(A, B)` 再 `add(..., C)` 不保证数值等价，编译器不得自动将分离的乘加合并为 `fmadd`。
]

== 掩码填充（`E_MASK`） <elementwise-mask>

`E_MASK` 位于 `q = 00`、`major4 = 0100`，使用 R 格式。`[25]` 必须为 0，`funct3 = 000` 为尾部掩码（Acc / Vec32），`001` 与 `010` 分别为下三角和上三角掩码（仅 Acc），`011..111` 保留。`xBound5[21:17]` 指定边界 Scalar 寄存器，`fill5[16:12]` 选择 `f32` 填充常量。

#rivet-encoding-figure(e-mask-schema, caption: [掩码填充格式 (E_MASK, R)])

#instruction-table(
  columns: (1fr, 0.5fr, 2fr, 2fr),
  caption: [掩码指令],
)[
  | Instruction   | Format  | Operation                                          | Summary                                                    |
  | :-----------: | :-----: | -------------------------------------------------- | ---------------------------------------------------------- |
  | `amask.tail`  | R       | D[i,j] = (i < nRows && j < nCols) ? S[i,j] : fill  | 保留行列坐标小于 `xBounds` 中 `nRows`、`nCols` 的源元素。  |
  | `amask.tril`  | R       | D[i,j] = (j - i <= xDelta) ? S[i,j] : fill         | 保留满足 $j - i <= "xDelta"$ 的源元素。                    |
  | `amask.triu`  | R       | D[i,j] = (j - i >= xDelta) ? S[i,j] : fill         | 保留满足 $j - i >= "xDelta"$ 的源元素。                    |
  | `vmask.tail`  | R       | D[j] = (j < xLen) ? S[j] : fill                    | 保留 lane 索引小于 `xLen` 的源元素。                       |
]

#manual-table(
  columns: (1fr, 2fr),
  caption: [fill5 常量码表],
)[
  | `fill5`         | `f32` 常量   |
  | --------------- | ------------ |
  | `00000`         | `+0.0`       |
  | `00001`         | `+1.0`       |
  | `00010`         | `-1.0`       |
  | `00011`         | `+2.0`       |
  | `00100`         | `-2.0`       |
  | `00101`         | `+0.5`       |
  | `00110`         | `-0.5`       |
  | `00111`         | $+infinity$  |
  | `01000`         | $-infinity$  |
  | `01001..11111`  | 保留         |
]

```asm
amask.tail  aD, aS, xBounds, fill
amask.tril  aD, aS, xDelta,  fill
amask.triu  aD, aS, xDelta,  fill
vmask.tail  vD, vS, xLen,    fill
```

边界操作数解释规则：
- `amask.tail`：`x[xBounds]` 低 32 位为无符号 `u32` 行数 `nRows`，高 32 位为无符号 `u32` 列数 `nCols`。
- `vmask.tail`：`x[xLen]` 按无符号 64-bit 整数（`u64`）解释。
- `amask.tril` / `amask.triu`：`x[xDelta]` 按有符号 64-bit 整数（`s64`）解释。

所有掩码指令在目的有效区域内执行 `D[p] ← keep(p) ? S[p] : fill`：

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

三角掩码在边界相等时保留元素：例如 `xDelta = 0` 时 `tril` 保留主对角线及其下方元素，`triu` 保留主对角线及其上方元素。

#example[
  *Attention score 因果掩码与 Vec32 Softmax 后处理*：

  ```asm
  # 因果掩码：保留 j - i <= xDelta，其余填 -inf
  amask.tril     aScore, aScore, xDelta, -inf

  # Vec32 Softmax 后处理
  vsub           v0, vScore, vMax
  vmul           v1, v0, vLog2e
  vexp2.approx   v2, v1
  vrcp.approx    v3, vSum
  vmul           vOut, v2, v3
  ```
]

= 规约 <reduction>

本章定义 VPU 规约指令族 `E_RED`（`q = 00`、`major4 = 0101`，R 格式），包含 Acc 按行规约和 Vec32 向量规约。

== 规约指令格式

行规约为每行产生一个结果写入 Vec32；向量规约将单值结果广播到目的 Vec32 的全部有效 lane。两类规约均支持 `sum`、`max`、`sumsq` 和 `argmax`，行规约另支持 `absmax`。

#instruction-table(caption: [规约指令])[
  | Instruction            | Format  | Operation                                                           | Summary                                          |
  | :--------------------: | :-----: | ------------------------------------------------------------------- | ------------------------------------------------ |
  | `areduce.rows.sum`     | R       | $"vD"[i] = sum_j "aS"[i,j]$                                         | 将 Acc 按行求和到 Vec32。                        |
  | `areduce.rows.max`     | R       | $"vD"[i] = max_j "aS"[i,j]$                                         | 将 Acc 按行取最大到 Vec32。                      |
  | `areduce.rows.sumsq`   | R       | $"vD"[i] = sum_j "aS"[i,j]^2$                                       | 将 Acc 每行有效元素的平方和写入 Vec32。          |
  | `areduce.rows.absmax`  | R       | $"vD"[i] = max_j abs("aS"[i,j])$                                    | 将 Acc 每行有效元素的绝对值最大写入 Vec32。      |
  | `areduce.rows.argmax`  | R       | $"vIdx"[i] = "best_index"$ #linebreak() $"vVal"[i] = "best_value"$  | 将每行最大值的索引与值分别写入两个 Vec32。       |
  | `vreduce.sum`          | R       | $"vD"[j] = sum_k "vS"[k]$                                           | 将 `f32` Vec32 有效 lane 求和，广播到 Vec32。    |
  | `vreduce.max`          | R       | $"vD"[j] = max_k "vS"[k]$                                           | 将 `f32` Vec32 有效 lane 取最大，广播到 Vec32。  |
  | `vreduce.sumsq`        | R       | $"vD"[j] = sum_k "vS"[k]^2$                                         | 将 `f32` Vec32 有效 lane 平方和，广播到 Vec32。  |
  | `vreduce.argmax`       | R       | $"vIdx"[j] = "best_index"$ #linebreak() $"vVal"[j] = "best_value"$  | 将最大值的逻辑索引与值分别广播到两个 Vec32。     |
]

`E_RED` 的 `sel3 = {dom2, 0}`：`dom2 = 01` 选择 Acc 行规约，`11` 选择 Vec32 向量规约，`00`/`10` 保留。`funct3` 为 `000`（`sum`）、`001`（`max`）、`010`（`sumsq`）、`011`（`argmax`）或 `100`（`absmax`，仅 Acc），`101..111` 保留。`[21:17]` 必须为 0。

单目的规约将 `vVal5[16:12]` 置 0，以 `D5[6:2]` 指定结果寄存器：

#rivet-encoding-figure(e-red-schema, caption: [单目的规约格式 (E_RED, R)])

`areduce.rows.argmax` 与 `vreduce.argmax` 以 `vVal5[16:12]` 指定 `f32` 值目的，以 `vIdx5[6:2]` 指定 `u32` 索引目的（两个目的均为 Vec32；`vIdx == vVal` 为保留编码，触发 `ILLEGAL_INST`）：

#rivet-encoding-figure(
  e-red-argmax-schema,
  caption: [argmax 规约格式 (E_RED, R)],
)

== 矩阵按行规约 <reduce-areduce>

```asm
areduce.rows.sum    vD, aS
areduce.rows.max    vD, aS
areduce.rows.sumsq  vD, aS
areduce.rows.absmax vD, aS
```

令源 `aS` 有效形状为 $R = op("rows")("aS")$、$C = op("cols")("aS")$，要求 $op("len")("vD") = R$（否则触发 `CFG_USAGE_ERR`）。各行按固定的相邻二叉树 `tree_reduce` 规约：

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

每层从左到右合并相邻节点；节点数为奇数时，最右节点直接进入下一层。

#manual-table(
  columns: (1.2fr, 3fr),
  inset: 3.5pt,
  caption: [行规约操作],
)[
  | 指令                   | 规约表达式                                        |
  | ---------------------- | ------------------------------------------------- |
  | `areduce.rows.sum`     | `tree_reduce(row, add_f32_rne)`                   |
  | `areduce.rows.max`     | `tree_reduce(row, pair_max)`                      |
  | `areduce.rows.sumsq`   | `tree_reduce([round_f32(x_j^2)]_j, add_f32_rne)`  |
  | `areduce.rows.absmax`  | `tree_reduce([absmax_leaf(x_j)]_j, pair_max)`     |
]

`pair_max` 取两数较大者；单侧为 NaN 返回另一侧，两侧均为 NaN 返回左侧；相等时 `+0` 与 `-0` 取 `+0`，其余相等值取左侧。`absmax_leaf(x)` 将 NaN 视为 `+0`，其余值取绝对值。

#note[
  `absmax` 仅定义行规约形式，把取绝对值与“NaN 视为 `+0`”融合进规约树，用于为 `aquant.rows.q8s32` 计算每行 scale。
]

== 向量规约 <reduce-vreduce>

```asm
vreduce.sum   vD, vS
vreduce.max   vD, vS
vreduce.sumsq vD, vS
```

`vreduce` 对 `vS[0..len(vS)-1]` 执行 `tree_reduce`，再将标量结果写入 `vD` 的每个有效 lane：

#manual-table(
  columns: (1fr, 3fr),
  inset: 3.5pt,
  caption: [向量规约操作],
)[
  | 指令             | 规约表达式                                        |
  | ---------------- | ------------------------------------------------- |
  | `vreduce.sum`    | `tree_reduce(vS, add_f32_rne)`                    |
  | `vreduce.max`    | `tree_reduce(vS, pair_max)`                       |
  | `vreduce.sumsq`  | `tree_reduce([round_f32(vS[j]^2)], add_f32_rne)`  |
]

== 最大值与索引规约 <reduce-argmax>

```asm
areduce.rows.argmax vIdx, vVal, aS
vreduce.argmax      vIdx, vVal, vS
```

两条指令均从 `f32` 源数据中找出最大值，将逻辑索引以 `u32` 写入 `vIdx`，将数值以 `f32` 写入 `vVal`。目的寄存器不得同号（`vIdx == vVal` 触发 `ILLEGAL_INST`）。

`argmax_tree` 沿用 @reduce-areduce 的相邻二叉树，节点携带 `(index, value)`：两候选均为数值时取较大者，相等（含 `+0` 与 `-0`）时取较小索引；单侧为 NaN 取另一侧，两侧均为 NaN 保留左侧（全 NaN 时返回索引 0 与首个元素的 NaN 位模式）。

`areduce.rows.argmax` 要求 `len(vIdx) == rows(aS)` 且 `len(vVal) == rows(aS)`：

```text
for 0 <= i < rows(aS):
    (best_index, best_value) ← argmax_tree((j, aS[i,j]) for 0 <= j < cols(aS))
    vIdx[i] ← best_index
    vVal[i] ← best_value
```

`vreduce.argmax` 将结果分别广播到 `vIdx` 和 `vVal` 的全部有效 lane：

```text
(best_index, best_value) ← argmax_tree((j, vS[j]) for 0 <= j < len(vS))
for 0 <= j < len(vIdx):
    vIdx[j] ← best_index
for 0 <= j < len(vVal):
    vVal[j] ← best_value
```

== 规约的 NaN 规则

#manual-table(
  caption: [规约的 NaN 规则],
)[
  | 规约                   | 有数值和 NaN                  | 全部为 NaN          | 说明                                |
  | ---------------------- | ----------------------------- | ------------------- | ----------------------------------- |
  | `sum` / `sumsq`        | 结果为 NaN                    | 结果为 NaN          | NaN 沿加法树传播。                  |
  | `max`                  | 忽略 NaN，得到数值结果        | 结果为 NaN          | 单侧为 NaN 时返回另一侧。           |
  | `absmax`               | NaN 视为 `+0`                 | 结果为 `+0`         | 用于量化 scale。                    |
  | `areduce.rows.argmax`  | 忽略 NaN，取最大数值及其索引  | 索引为 0，值为 NaN  | 数值并列时取较小索引。              |
  | `vreduce.argmax`       | 忽略 NaN，取最大数值及其索引  | 索引为 0，值为 NaN  | 索引与值分别广播；并列取较小索引。  |
]

#example[
  *RMSNorm 行规约*：设每行有 $N$ 个有效元素，`xInvN` 和 `xEps` 低 32 位分别保存 $1 / N$ 和 $epsilon$ 的 `f32` 位模式：

  ```asm
  areduce.rows.sumsq vSumSq, aX
  vmulx              vMeanSq, vSumSq, xInvN
  vaddx              vMeanSq, vMeanSq, xEps
  vrsqrt.approx      vInv, vMeanSq
  amulv.byrow        aY, aX, vInv
  ```

  $
    "vMeanSq"_i & = (1 / N) sum_(j=0)^(N-1) ("aX"_(i,j))^2 + epsilon \
     "aY"_(i,j) & = "aX"_(i,j) op("rsqrt.approx")("vMeanSq"_i)
  $
]

= 指令集清单 <instructions>

本章汇总全部 95 条 NPU 指令的格式、完整 32 位编码与定义章节。标量指令见 RV64IM 规范。

== 标量、同步与配置

#instruction-index(
  columns: (1fr, 0.5fr, 2.2fr, 0.8fr),
  caption: [同步与配置指令清单],
)[
  | Instruction   | Format  | Encoding                                   | Section       |
  | :-----------: | :-----: | :----------------------------------------- | :------------ |
  | `fence.mem`   | Z       | `0111 000 000 00000 00000 00000 00000 10`  | @scalar-sync  |
  | `fence.sa`    | Z       | `0111 000 001 00000 00000 00000 00000 10`  | @scalar-sync  |
  | `fence.all`   | Z       | `0111 000 010 00000 00000 00000 00000 10`  | @scalar-sync  |
  | `kernel.end`  | Z       | `0111 000 011 00000 00000 00000 00000 10`  | @scalar-sync  |
  | `mc.seti`     | I       | #operand-bits("0100 00 000 0000 ?????? ?????? ????? 10", "cols", "rows", "mcK")  | @cfg-seti     |
  | `vc.seti`     | I       | #operand-bits("0100 01 000 0000000000 ?????? ????? 10", "len", "vcK")   | @cfg-seti     |
  | `md.seti`     | I       | #operand-bits("0100 10 000 ???????????????? ????? 10", "stride", "mdK")    | @cfg-seti     |
  | `md.seti.t`   | I       | #operand-bits("0100 10 001 ???????????????? ????? 10", "stride", "mdK")    | @cfg-seti     |
  | `mc.setx`     | R       | #operand-bits("0101 000 000 00000 ????? ????? ????? 10", "xCols", "xRows", "mcK")  | @cfg-reg      |
  | `vc.setx`     | R       | #operand-bits("0101 010 000 00000 00000 ????? ????? 10", "xLen", "vcK")  | @cfg-reg      |
  | `md.setx`     | R       | #operand-bits("0101 100 000 00000 00000 ????? ????? 10", "xStride", "mdK")  | @cfg-reg      |
  | `md.setx.t`   | R       | #operand-bits("0101 101 000 00000 00000 ????? ????? 10", "xStride", "mdK")  | @cfg-reg      |
  | `bind.cfg`    | R       | #operand-bits("0110 ??0 000 00000 ????? ????? ????? 10", "dom2", "N", "K", "D")  | @cfg-bind     |
  | `bind.mem`    | R       | #operand-bits("0110 ??1 000 00000 ????? ????? ????? 10", "dom2", "N", "K", "D")  | @cfg-bind     |
]

== 地址与访存

#instruction-index(caption: [地址与访存指令清单])[
  | Instruction     | Format  | Encoding                                   | Section      |
  | :-------------: | :-----: | :----------------------------------------- | :----------- |
  | `tload`         | M       | #operand-bits("0000 000 000 ?????????? ????? ????? 01", "uimm10", "xBase", "tD")   | @mem-block   |
  | `tstore`        | M       | #operand-bits("0000 000 001 ?????????? ????? ????? 01", "uimm10", "xBase", "tS")   | @mem-block   |
  | `aload`         | M       | #operand-bits("0000 010 000 ?????????? ????? ????? 01", "uimm10", "xBase", "aD")   | @mem-block   |
  | `astore`        | M       | #operand-bits("0000 010 001 ?????????? ????? ????? 01", "uimm10", "xBase", "aS")   | @mem-block   |
  | `vload`         | M       | #operand-bits("0000 110 000 ?????????? ????? ????? 01", "uimm10", "xBase", "vD")   | @mem-block   |
  | `vstore`        | M       | #operand-bits("0000 110 001 ?????????? ????? ????? 01", "uimm10", "xBase", "vS")   | @mem-block   |
  | `tload.gather`  | R       | #operand-bits("0000 000 010 00000 ????? ????? ????? 01", "vIdx", "xBase", "tD")  | @mem-gather  |
  | `vload.gather`  | R       | #operand-bits("0000 110 010 00000 ????? ????? ????? 01", "vIdx", "xBase", "vD")  | @mem-gather  |
]

== 填充与搬运

#instruction-index(caption: [填充与搬运指令清单])[
  | Instruction     | Format  | Encoding                                   | Section        |
  | :-------------: | :-----: | :----------------------------------------- | :------------- |
  | `afill`         | I       | #operand-bits("0001 01 000 ???????????????? ????? 01", "imm16", "aD")    | @fill-instr    |
  | `vfill`         | I       | #operand-bits("0001 11 000 ???????????????? ????? 01", "imm16", "vD")    | @fill-instr    |
  | `afillx`        | R       | #operand-bits("0010 010 000 00000 00000 ????? ????? 01", "xS", "aD")  | @fill-instr    |
  | `vfillx`        | R       | #operand-bits("0010 110 000 00000 00000 ????? ????? 01", "xS", "vD")  | @fill-instr    |
  | `acopy`         | R       | #operand-bits("0010 010 001 00000 00000 ????? ????? 01", "aS", "aD")  | @copy-instr    |
  | `vcopy`         | R       | #operand-bits("0010 110 001 00000 00000 ????? ????? 01", "vS", "vD")  | @copy-instr    |
  | `ainsert.row`   | R       | #operand-bits("0011 00? 000 00000 ????? ????? ????? 01", "IS", "rd", "vS", "aD")  | @row-move-acc  |
  | `aextract.row`  | R       | #operand-bits("0011 00? 001 00000 ????? ????? ????? 01", "IS", "rs", "aS", "vD")  | @row-move-acc  |
  | `vinsert`       | R       | #operand-bits("0011 00? 010 00000 ????? ????? ????? 01", "IS", "lane", "xS", "vD")  | @lane-move     |
  | `vbroadcast`    | R       | #operand-bits("0011 00? 011 00000 ????? ????? ????? 01", "IS", "lane", "vS", "vD")  | @lane-move     |
]

== 矩阵乘、流出与量化

#instruction-index(caption: [矩阵乘、流出与量化指令清单])[
  | Instruction          | Format  | Encoding                                   | Section              |
  | :------------------: | :-----: | :----------------------------------------- | :------------------- |
  | `mma.nt.zero`        | R       | #operand-bits("0000 000 000 00000 ????? ????? ????? 10", "tB", "tA", "cD")  | @matrix-mma          |
  | `mma.nt.acc`         | R       | #operand-bits("0000 000 001 00000 ????? ????? ????? 10", "tB", "tA", "cD")  | @matrix-mma          |
  | `vmma.nt.zero`       | R       | #operand-bits("0000 000 010 ????? ????? ????? ????? 10", "row", "tB", "tA", "cD")  | @matrix-vmma-nt      |
  | `vmma.nt.acc`        | R       | #operand-bits("0000 000 011 ????? ????? ????? ????? 10", "row", "tB", "tA", "cD")  | @matrix-vmma-nt      |
  | `adrain`             | R       | #operand-bits("0001 000 000 ???00 ????? ????? ????? 10", "cS", "vCol", "vRow", "aD")  | @matrix-drain        |
  | `adrain.add`         | R       | #operand-bits("0001 000 001 ???00 ????? ????? ????? 10", "cS", "vCol", "vRow", "aD")  | @matrix-drain        |
  | `adrain.f32`         | R       | #operand-bits("0001 000 010 ???00 00000 00000 ????? 10", "cS", "aD")  | @matrix-drain        |
  | `vdrain`             | R       | #operand-bits("0001 100 000 ???00 ????? ????? ????? 10", "cS", "vCol", "xRow", "vD")  | @matrix-drain        |
  | `vdrain.add`         | R       | #operand-bits("0001 100 001 ???00 ????? ????? ????? 10", "cS", "vCol", "xRow", "vD")  | @matrix-drain        |
  | `vdrain.f32`         | R       | #operand-bits("0001 100 010 ???00 00000 00000 ????? 10", "cS", "vD")  | @matrix-drain        |
  | `aquant.rows.q8s32`  | R       | #operand-bits("0010 000 000 00000 ????? ????? ????? 10", "vScale", "aS", "tD")  | @quantization-quant  |
  | `tdequant.rows.f32`  | R       | #operand-bits("0010 000 001 00000 ????? ????? ????? 10", "vScale", "tS", "aD")  | @quantization-quant  |
]

== 逐元素运算、广播与掩码

#instruction-index(caption: [Acc 二元逐元素指令清单])[
  | Instruction  | Format  | Encoding                                  | Section           |
  | :----------: | :-----: | :----------------------------------------- | :---------------- |
  | `aadd`       | R       | #operand-bits("0000 010 000 00000 ????? ????? ????? 00", "aB", "aA", "aD")  | @elementwise-ops  |
  | `aaddx`      | R       | #operand-bits("0000 011 000 00000 ????? ????? ????? 00", "xS", "aA", "aD")  | @elementwise-ops  |
  | `asub`       | R       | #operand-bits("0000 010 001 00000 ????? ????? ????? 00", "aB", "aA", "aD")  | @elementwise-ops  |
  | `asubx`      | R       | #operand-bits("0000 011 001 00000 ????? ????? ????? 00", "xS", "aA", "aD")  | @elementwise-ops  |
  | `amul`       | R       | #operand-bits("0000 010 010 00000 ????? ????? ????? 00", "aB", "aA", "aD")  | @elementwise-ops  |
  | `amulx`      | R       | #operand-bits("0000 011 010 00000 ????? ????? ????? 00", "xS", "aA", "aD")  | @elementwise-ops  |
  | `amin`       | R       | #operand-bits("0000 010 011 00000 ????? ????? ????? 00", "aB", "aA", "aD")  | @elementwise-ops  |
  | `aminx`      | R       | #operand-bits("0000 011 011 00000 ????? ????? ????? 00", "xS", "aA", "aD")  | @elementwise-ops  |
  | `amax`       | R       | #operand-bits("0000 010 100 00000 ????? ????? ????? 00", "aB", "aA", "aD")  | @elementwise-ops  |
  | `amaxx`      | R       | #operand-bits("0000 011 100 00000 ????? ????? ????? 00", "xS", "aA", "aD")  | @elementwise-ops  |
]

#instruction-index(caption: [Vec32 二元逐元素指令清单])[
  | Instruction  | Format  | Encoding                                   | Section           |
  | :----------: | :-----: | :----------------------------------------- | :---------------- |
  | `vadd`       | R       | #operand-bits("0000 110 000 00000 ????? ????? ????? 00", "vB", "vA", "vD")  | @elementwise-ops  |
  | `vaddx`      | R       | #operand-bits("0000 111 000 00000 ????? ????? ????? 00", "xS", "vA", "vD")  | @elementwise-ops  |
  | `vsub`       | R       | #operand-bits("0000 110 001 00000 ????? ????? ????? 00", "vB", "vA", "vD")  | @elementwise-ops  |
  | `vsubx`      | R       | #operand-bits("0000 111 001 00000 ????? ????? ????? 00", "xS", "vA", "vD")  | @elementwise-ops  |
  | `vmul`       | R       | #operand-bits("0000 110 010 00000 ????? ????? ????? 00", "vB", "vA", "vD")  | @elementwise-ops  |
  | `vmulx`      | R       | #operand-bits("0000 111 010 00000 ????? ????? ????? 00", "xS", "vA", "vD")  | @elementwise-ops  |
  | `vmin`       | R       | #operand-bits("0000 110 011 00000 ????? ????? ????? 00", "vB", "vA", "vD")  | @elementwise-ops  |
  | `vminx`      | R       | #operand-bits("0000 111 011 00000 ????? ????? ????? 00", "xS", "vA", "vD")  | @elementwise-ops  |
  | `vmax`       | R       | #operand-bits("0000 110 100 00000 ????? ????? ????? 00", "vB", "vA", "vD")  | @elementwise-ops  |
  | `vmaxx`      | R       | #operand-bits("0000 111 100 00000 ????? ????? ????? 00", "xS", "vA", "vD")  | @elementwise-ops  |
]

#instruction-index(caption: [向量广播指令清单])[
  | Instruction    | Format  | Encoding                                   | Section             |
  | :------------: | :-----: | :----------------------------------------- | :------------------ |
  | `aaddv.byrow`  | R       | #operand-bits("0001 000 000 00000 ????? ????? ????? 00", "vS", "aA", "aD")  | @elementwise-bcast  |
  | `asubv.byrow`  | R       | #operand-bits("0001 000 001 00000 ????? ????? ????? 00", "vS", "aA", "aD")  | @elementwise-bcast  |
  | `amulv.byrow`  | R       | #operand-bits("0001 000 010 00000 ????? ????? ????? 00", "vS", "aA", "aD")  | @elementwise-bcast  |
  | `aaddv.bycol`  | R       | #operand-bits("0001 001 000 00000 ????? ????? ????? 00", "vS", "aA", "aD")  | @elementwise-bcast  |
  | `asubv.bycol`  | R       | #operand-bits("0001 001 001 00000 ????? ????? ????? 00", "vS", "aA", "aD")  | @elementwise-bcast  |
  | `amulv.bycol`  | R       | #operand-bits("0001 001 010 00000 ????? ????? ????? 00", "vS", "aA", "aD")  | @elementwise-bcast  |
]

#instruction-index(caption: [一元与近似特殊函数指令清单])[
  | Instruction      | Format  | Encoding                                   | Section              |
  | :--------------: | :-----: | :----------------------------------------- | :------------------- |
  | `aabs`           | R       | #operand-bits("0010 010 000 00000 00000 ????? ????? 00", "aS", "aD")  | @elementwise-approx  |
  | `aneg`           | R       | #operand-bits("0010 010 001 00000 00000 ????? ????? 00", "aS", "aD")  | @elementwise-approx  |
  | `aexp2.approx`   | R       | #operand-bits("0010 010 010 00000 00000 ????? ????? 00", "aS", "aD")  | @elementwise-approx  |
  | `arcp.approx`    | R       | #operand-bits("0010 010 011 00000 00000 ????? ????? 00", "aS", "aD")  | @elementwise-approx  |
  | `arsqrt.approx`  | R       | #operand-bits("0010 010 100 00000 00000 ????? ????? 00", "aS", "aD")  | @elementwise-approx  |
  | `vabs`           | R       | #operand-bits("0010 110 000 00000 00000 ????? ????? 00", "vS", "vD")  | @elementwise-approx  |
  | `vneg`           | R       | #operand-bits("0010 110 001 00000 00000 ????? ????? 00", "vS", "vD")  | @elementwise-approx  |
  | `vexp2.approx`   | R       | #operand-bits("0010 110 010 00000 00000 ????? ????? 00", "vS", "vD")  | @elementwise-approx  |
  | `vrcp.approx`    | R       | #operand-bits("0010 110 011 00000 00000 ????? ????? 00", "vS", "vD")  | @elementwise-approx  |
  | `vrsqrt.approx`  | R       | #operand-bits("0010 110 100 00000 00000 ????? ????? 00", "vS", "vD")  | @elementwise-approx  |
]

#instruction-index(caption: [融合乘加与掩码指令清单])[
  | Instruction   | Format  | Encoding                                   | Section            |
  | :-----------: | :-----: | :----------------------------------------- | :----------------- |
  | `afmadd`      | R       | #operand-bits("0011 010 000 ????? ????? ????? ????? 00", "aC", "aB", "aA", "aD")  | @elementwise-fma   |
  | `vfmadd`      | R       | #operand-bits("0011 110 000 ????? ????? ????? ????? 00", "vC", "vB", "vA", "vD")  | @elementwise-fma   |
  | `amask.tail`  | R       | #operand-bits("0100 010 000 ????? ????? ????? ????? 00", "xBounds", "fill", "aS", "aD")  | @elementwise-mask  |
  | `amask.tril`  | R       | #operand-bits("0100 010 001 ????? ????? ????? ????? 00", "xDelta", "fill", "aS", "aD")  | @elementwise-mask  |
  | `amask.triu`  | R       | #operand-bits("0100 010 010 ????? ????? ????? ????? 00", "xDelta", "fill", "aS", "aD")  | @elementwise-mask  |
  | `vmask.tail`  | R       | #operand-bits("0100 110 000 ????? ????? ????? ????? 00", "xLen", "fill", "vS", "vD")  | @elementwise-mask  |
]

== 规约

#instruction-index(caption: [规约指令清单])[
  | Instruction            | Format  | Encoding                                   | Section          |
  | :--------------------: | :-----: | :----------------------------------------- | :--------------- |
  | `areduce.rows.sum`     | R       | #operand-bits("0101 010 000 00000 00000 ????? ????? 00", "aS", "vD")  | @reduce-areduce  |
  | `areduce.rows.max`     | R       | #operand-bits("0101 010 001 00000 00000 ????? ????? 00", "aS", "vD")  | @reduce-areduce  |
  | `areduce.rows.sumsq`   | R       | #operand-bits("0101 010 010 00000 00000 ????? ????? 00", "aS", "vD")  | @reduce-areduce  |
  | `areduce.rows.argmax`  | R       | #operand-bits("0101 010 011 00000 ????? ????? ????? 00", "vVal", "aS", "vIdx")  | @reduce-argmax   |
  | `areduce.rows.absmax`  | R       | #operand-bits("0101 010 100 00000 00000 ????? ????? 00", "aS", "vD")  | @reduce-areduce  |
  | `vreduce.sum`          | R       | #operand-bits("0101 110 000 00000 00000 ????? ????? 00", "vS", "vD")  | @reduce-vreduce  |
  | `vreduce.max`          | R       | #operand-bits("0101 110 001 00000 00000 ????? ????? 00", "vS", "vD")  | @reduce-vreduce  |
  | `vreduce.sumsq`        | R       | #operand-bits("0101 110 010 00000 00000 ????? ????? 00", "vS", "vD")  | @reduce-vreduce  |
  | `vreduce.argmax`       | R       | #operand-bits("0101 110 011 00000 ????? ????? ????? 00", "vVal", "vS", "vIdx")  | @reduce-argmax   |
]
