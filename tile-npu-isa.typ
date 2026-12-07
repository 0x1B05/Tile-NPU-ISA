#import "style.typ": *
#import "rivet/rivet.typ": *

#show: setup

#align(center)[
  #v(18mm)
  #text(size: 25pt, weight: "bold")[Tile NPU 指令集手册]
  #v(5mm)
  #text(size: 14pt)[Tile-oriented Instruction Set Architecture]
  #v(12mm)
  #line(length: 55%, stroke: 1.2pt + rgb("446e9b"))
  #v(8mm)
  *版本 1.0（草案）*
  #v(18mm)
  本手册规定 Tile NPU 的指令集架构，涵盖编程模型、指令编码与指令语义。
]
#outline()

#heading(level: 1, numbering: none)[前言]

本手册规定 Tile NPU 的指令集架构。@overview 给出架构状态、数值规则、执行与内存序、异常模型及指令编码格式；@ctrl-cfg 至 @reduction 按功能分类定义全部 NPU 指令的语义；@instructions 汇总全部 NPU 指令的二进制编码。

记法约定：
- 指令助记符、寄存器名与字段名使用等宽字体（如 `vadd`、`a0`、`max_row`）。
- 花括号表示该位置可取的一组文本，例如 `{t,a}{load,store}` 展开为 `tload`、`tstore`、`aload` 和 `astore`；同一表达式出现多组花括号时展开为全部组合。
- 汇编语法按目的操作数在前、源操作数在后的顺序书写，各指令的操作数顺序以对应章节的语法定义为准。
- 位段记号 `x[hi:lo]` 表示从位 `hi` 到位 `lo` 的连续位（含两端，位 0 为最低有效位）；字段名末尾数字表示位宽（如 `uimm10`、`cS2`），作为汇编操作数时省略位宽后缀。
- 指令表“操作”列用赋值式描述指令在目的寄存器有效区域上的效果。矩阵元素坐标写作 `[i,j]`，向量元素坐标写作 `[j]`，同时适用于矩阵与向量时写作 `[p]`。

指令表与伪代码使用的通用操作数记号如下：

#manual-table(
  columns: (1.8fr, 5fr),
  caption: [通用操作数记号],
)[
  | 记号                         | 含义                                                                      |
  | ---------------------------- | ------------------------------------------------------------------------- |
  | `D`                          | 目的寄存器，对应 `tD`、`aD`、`vD`、`cD` 或配置寄存器 `mcK`、`vcK`、`mdK`  |
  | `A`、`B`                     | 第一、第二源寄存器，对应 `tA`、`tB`、`aA`、`aB`、`vA`、`vB`               |
  | `S`                          | 单源寄存器、store 源寄存器、广播向量源或累加器源 `cS`                     |
  | `C`                          | 融合乘加的加数寄存器，对应 `aC` 或 `vC`                                   |
  | `imm`                        | 立即数                                                                    |
  | `xS`、`xBase`                | Scalar 源寄存器编号                                                       |
  | `x[r]`                       | Scalar 寄存器 `r` 的 64-bit 值                                            |
  | `xBounds`、`xLen`、`xDelta`  | 掩码边界操作数：打包行列数、有效长度或有符号对角线偏移                    |
  | `[i,j]`、`[j]`、`[p]`        | 矩阵元素坐标、向量 lane 索引、矩阵与向量通用元素坐标                      |
  | `[rd,j]`、`[rs,j]`           | 行搬运指令选中的目的行与源行元素坐标                                      |
]

伪代码与操作表达式使用的函数及算子记号如下：

#manual-table(
  columns: (1.8fr, 5fr),
  caption: [伪代码与操作表达式记号],
)[
  | 记号                                                  | 含义                                                                      |
  | ----------------------------------------------------- | ------------------------------------------------------------------------- |
  | `addr(i,j)`、`addr(j)`                                | 整块访存元素字节地址，见 @mem-block                                       |
  | `gaddr(i,j)`、`gaddr(j)`                              | Gather 访存元素字节地址，见 @mem-gather                                   |
  | `min(a, b)`、`max(a, b)`                              | 逐元素取小 / 取大，按 IEEE 754 `minNum` / `maxNum` 语义                   |
  | `abs(a)`                                              | 逐元素绝对值（清零符号位）                                                |
  | `fma(a, b, c)`                                        | 融合乘加 $a times b + c$，单次 `f32` RNE 舍入                             |
  | `round_f32(x)`                                        | 按 IEEE 754 `f32` 最近偶数（RNE）舍入                                     |
  | `wrap32(x)`                                           | 32-bit 二进制补码截断回绕                                                 |
  | `sext(v)`、`zext(v)`、`zext64(v)`                     | 有符号扩展、零扩展、零扩展至 64-bit 无符号整数                            |
  | `f32(v)`                                              | 转换为 `f32`                                                              |
  | `bf16_to_f32(imm)`                                    | 将 16-bit BF16 位模式零扩展并左移 16 bit 得到 `f32` 位模式                |
  | `decode_scalar(xS)`                                   | 将 `x[xS][31:0]` 按原始位模式解释为 `f32`                                 |
  | `quant_q8s32(x, s)`、`div_f32(x, s)`、`sat_rne(x)`    | `q8s32` 量化、`f32` RNE 除法与饱和取整，定义见 @quantization              |
  | `exp2_approx(x)`、`rcp_approx(x)`、`rsqrt_approx(x)`  | `f32` 近似 $2^x$、$1 \/ x$、$1 \/ sqrt(x)$，见 @elementwise-approx        |
  | $sum_j$、$max_j$、$max_j abs(...)$                    | 对下标 $j$ 归约求和、取大、取绝对值最大                                   |
  | `tree_reduce(...)`、`argmax_tree(...)`                | 相邻二叉树归约与最大值索引归约，定义见 @reduce-areduce 与 @reduce-argmax  |
  | `add_f32_rne(a, b)`、`pair_max`、`absmax_leaf(x)`     | 归约树节点算子，定义见 @reduce-areduce                                    |
]

= 指令集概览 <overview>

Tile NPU 是面向二维矩阵块（Tile）与一维向量计算的处理器架构，在 RV64IM 标量指令集之上扩展专用矩阵乘、向量运算、归约、量化及块访存指令。

== 架构状态 <model>

单个 Tile NPU 硬件线程（hart）的架构状态由程序计数器 `pc`、五类数据寄存器、三组共享配置寄存器及寄存器绑定表构成。

=== 数据寄存器

架构定义五类数据寄存器：`Tile`、`Vec` 和 `Scalar` 各 32 个，`Acc` 为 16 个，`MatC` 为 4 个。其中 `Tile` 为 8-bit 元素二维寄存器，`Acc` 与 `MatC` 为 32-bit 元素二维寄存器（最大维度均为 $32 times 32$）；`Vec` 为 32-bit 元素一维向量寄存器（最大 32 lane）；`Scalar` 为 64-bit 通用标量寄存器，由 RV64IM 指令操作（见 @scalar-sync），其中 `x0` 恒为 0，其余四类寄存器由本手册定义的 NPU 指令操作。

#manual-table(
  columns: (1.0fr, 1fr, 1.8fr, 3fr),
  caption: [数据寄存器],
)[
  | 寄存器类  | 汇编名称   | 物理容量                              | 主要用途                               |
  | :-------: | :--------: | ------------------------------------- | -------------------------------------- |
  | Tile      | `t0..t31`  | $32 times 32 times 8 "bit" = 1$ KiB   | 矩阵输入、权重与量化数据               |
  | Acc       | `a0..a15`  | $32 times 32 times 32 "bit" = 4$ KiB  | 32-bit 二维矩阵运算、访存与矩阵乘输出  |
  | Vec       | `v0..v31`  | $32 times 32 "bit" = 128$ B           | 向量运算、归约结果、行状态与缩放因子   |
  | MatC      | `c0..c3`   | $32 times 32 times 32 "bit" = 4$ KiB  | 矩阵乘与点积专用累加器                 |
  | Scalar    | `x0..x31`  | $64$ bit $= 8$ B                      | 访存基址、循环控制、索引与标量操作数   |
]

=== 共享配置寄存器与绑定表

配置寄存器独立于数据寄存器，分为 `MC`、`VC` 和 `MD` 三组，每组包含 8 个寄存器（编号 `0..7`），每个 `Tile` 和 `Acc` 寄存器关联一对 3-bit 绑定编号 `(mc_id, md_id)`，每个 `Vec` 寄存器关联 `(vc_id, md_id)`：

#manual-table(
  columns: (1.28fr, 0.86fr, 1.2fr, 2.75fr, 1.41fr),
  caption: [共享配置寄存器],
)[
  | 配置组            | 汇编名称    | 适用对象        | 字段                                                                      | `0` 号默认值                                                    |
  | :---------------: | :---------: | :-------------: | ------------------------------------------------------------------------- | --------------------------------------------------------------- |
  | `MC`：二维形状    | `mc0..mc7`  | Tile、Acc       | `max_row`（5b，最大有效行号） #linebreak() `max_col`（5b，最大有效列号）  | `max_row = 31` #linebreak() `max_col = 31`                      |
  | `VC`：一维长度    | `vc0..vc7`  | Vec             | `max_idx`（5b，最大有效 lane 号）                                         | `max_idx = 31`                                                  |
  | `MD`：访存描述符  | `md0..md7`  | Tile、Acc、Vec  | `stride_bytes`（32b，无符号字节步长）                                     | Tile：`32 B` #linebreak() Acc：`128 B` #linebreak() Vec：`4 B`  |
]

NPU 指令按程序序使用当前绑定的配置寄存器确定有效区域与访存视图：`Tile` 与 `Acc` 的有效区域涵盖满足 $0 <= i <= op("max_row")$、$0 <= j <= op("max_col")$ 的元素，`Vec` 的有效区域涵盖满足 $0 <= j <= op("max_idx")$ 的元素。`MatC` 不绑定配置寄存器，而是在每个寄存器内部维护有效标志 `valid` 与有效边界 `(max_row, max_col)`。

`mc0`、`vc0` 与 `md0` 为只读默认配置寄存器，以 `0` 号配置寄存器为目的的配置写指令按空操作（NOP）处理。复位或 kernel 启动时，可写配置寄存器 `mc1..mc7` 与 `vc1..vc7` 全部位置 1，即默认满尺寸，`md1..md7` 清零（`stride_bytes = 0`）。

数据寄存器绑定 `md0` 时，访存按指令所属寄存器类自动采用上表默认连续步长（`Tile` 为 32 B、`Acc` 为 128 B、`Vec` 为 4 B）。`MD` 中的 `stride_bytes` 用于确定访存指令的元素地址映射，具体地址计算与转置访存规则见 @memory。

=== 复位与启动状态

硬件复位（`RESET`）及主机启动 kernel（`START`）后，各架构状态按如下规则初始化：

#manual-table(
  columns: (2.3fr, 3.7fr),
  caption: [复位与 kernel 启动时的架构状态],
)[
  | 架构状态                           | 初始值                                         |
  | ---------------------------------- | ---------------------------------------------- |
  | `pc`                               | 启动时设为 `ENTRY_PC`；复位后停止取指          |
  | `x0`                               | 恒为 `0`                                       |
  | `x1..x31`                          | 全部清零（`0`）                                |
  | `t0..t31`、`a0..a15`、`v0..v31`    | 全部物理元素清零（`0`）                        |
  | `c0..c3`                           | `valid = 0`（数据与维度无效）                  |
  | `mc1..mc7`、`vc1..vc7`             | 全部置 1（最大有效下标为 `31`，即默认满尺寸）  |
  | `md1..md7`                         | 全部清零（`stride_bytes = 0`）                 |
  | 绑定表                             | 所有 `Tile`、`Acc`、`Vec` 均绑定至 `(0, 0)`    |
  | `ERR_FLAGS`、`ERR_PC`、`ERR_ADDR`  | 全部清零（`0`）                                |
  | `STATUS`                           | 复位后为 `IDLE`；启动后为 `RUNNING`            |
]

== 数值格式与浮点规则 <numeric-rules>

本架构涉及四类元素数值格式：

- `i8`：8-bit 有符号二进制补码整数（$[-128, 127]$），用于 `Tile` 矩阵数据及 `q8s32` 量化结果。
- `i32`：32-bit 有符号二进制补码整数，用于 `MatC` 内部累加，溢出时按低 32 位截断回绕（`wrap32`）。
- `u32`：32-bit 无符号整数，用于 `argmax` 索引输出、`gather` 索引输入及 `amask.tail` 边界打包。
- `f32`：IEEE 754 binary32 单精度浮点数，用于 `Acc` 与 `Vec` 的全部算术、累加器导出、归约与量化运算。

`f32` 运算总体遵循 IEEE 754 binary32 规范，除近似特殊函数外，所有 `f32` 运算均采用最近偶数舍入（RNE），并保留非正规数语义；近似特殊函数（`exp2.approx`、`rcp.approx`、`rsqrt.approx`）不要求正确舍入，允许对非正规输入或结果执行保持符号置零（FTZ），详见 @elementwise-approx。

在 NaN 处理上，常规 `f32` 算术运算与近似特殊函数产生 NaN 时统一输出标准安静 NaN（`0x7fc00000`）。其余指令的 NaN 行为按类别区分：`abs` 与 `neg` 为纯符号位操作，仅清零或翻转符号位而不改变其余位；逐元素 `min` 与 `max` 遵循 `minNum` / `maxNum` 语义，单侧为 NaN 时返回另一侧数值，两侧均为 NaN 时输出 `0x7fc00000`；归约与量化指令的特殊 NaN 规则分别见 @reduction 与 @quantization。

== 执行模型与内存序 <memory-model>

本手册定义单硬件线程（hart）模型。hart 维护程序计数器 `pc` 及前述全部架构状态。所有指令均为定长 32 bit，按 `pc` 从小端序内存中顺序取指。最低两位 `q[1:0] = 11` 的指令按 RV64IM 规范执行，其余 `q` 值按本手册执行。

所有指令对架构寄存器（数据寄存器、`MatC`、配置寄存器与绑定表）的读写按程序序生效。无论具体实现是否异步执行 NPU 指令，硬件须自动维护标量指令与 NPU 指令之间的寄存器及配置数据相关性（RAW、WAR、WAW），软件无需为寄存器数据相关或配置修改插入同步指令。

除另有规定外，所有写入 `Tile`、`Acc` 或 `Vec` 的 NPU 指令仅更新目的寄存器的有效区域，有效区域之外的物理元素保持原值。除明确禁止寄存器同号的情形（如 `argmax` 要求 `vIdx != vVal`）外，指令的源寄存器与目的寄存器允许相同，其语义等价于先读取全部源操作数，再写入目的操作数。

内存按字节寻址，采用小端序，地址按 64-bit 无符号整数计算，有效物理地址空间为平台定义的 `u48` 字节范围。标量访存遵循 RV64IM 规范，须按访问宽度自然对齐。NPU 访存仅访问有效区域覆盖的字节：`Tile` 按字节访问，无额外对齐约束；`Acc` 与 `Vec` 的整块访存及 `vload.gather` 均要求有效基址（整块访存为 `eff_addr`，`gather` 为 `x[xBase]`）与绑定 `MD` 的 `stride_bytes` 均为 4 字节对齐，否则在指令提交前同步触发 `NPU_MEM_MISALIGN` 异常。

所有 NPU 访存指令（load、store 与 gather）之间按程序序保持读写一致。程序序在先的标量 store 写入的字节对程序序在后的 NPU load（含 gather）可见。若程序序在先的 NPU load（含 gather）后接地址重叠的标量 store，或程序序在先的 NPU store 后接地址重叠的标量 load 或 store，软件须在两者之间执行 `fence.mem` 或 `fence.all` 以保证程序序。

== 异常模型与主机交互 <exception-model>

Tile NPU 不支持核内陷入（trap）与异常恢复。任一异常发生时，硬件置位 `ERR_FLAGS` 中对应标志并转入 `FAULT` 状态停机，由主机读取状态后重置或启动下一 kernel。

=== 主机可见控制与状态寄存器

主机通过平台 MMIO 或顶层控制接口访问以下寄存器（各寄存器的地址偏移以及 `CTRL` 中 `START`/`RESET` 的位定义由平台确定）：

#manual-table(
  columns: (1.0fr, 0.5fr, 0.6fr, 3.6fr),
  caption: [主机可见控制与异常状态寄存器],
)[
  | 寄存器       | 位宽  | 权限     | 语义                                                                              |
  | ------------ | :---: | :------: | --------------------------------------------------------------------------------- |
  | `CTRL`       | 32b   | Host W   | 写 `START` 按启动状态表初始化架构状态并启动 kernel；写 `RESET` 复位至 `IDLE` 态   |
  | `ENTRY_PC`   | 64b   | Host RW  | kernel 入口地址（须 4 字节对齐）                                                  |
  | `STATUS`     | 32b   | Host R   | `[1:0]` 为运行态：`00 = IDLE`，`01 = RUNNING`，`10 = DONE`，`11 = FAULT`          |
  | `ERR_FLAGS`  | 32b   | Host R   | 32-bit 异常位图，各位置 1 后保持至下次 `START` 或 `RESET`；非零时进入 `FAULT` 态  |
  | `ERR_PC`     | 64b   | Host R   | 首个同步异常指令的 `pc`；无同步异常时为 `0`                                       |
  | `ERR_ADDR`   | 64b   | Host R   | 首个访存异常对应的有效地址；无访存异常或异步异常未上报地址时为 `0`                |
]

=== `ERR_FLAGS` 异常位图

`ERR_FLAGS` 为 32-bit 粘滞（sticky）异常位图，各位定义如下：

#rivet-flags-figure(err-flags-schema, caption: [ERR_FLAGS 32-bit 异常状态位图])

#manual-table(
  columns: (0.45fr, 1.55fr, 0.7fr, 3.3fr),
  caption: [ERR_FLAGS 异常位定义],
)[
  | 位        | 名称                   | 类型  | 触发条件                                                                                                                                                                                      |
  | :-------: | ---------------------- | :---: | --------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
  | `0`       | `INST_MISALIGN`        | 同步  | 取指、分支或跳转目标 `pc` 未按 4 字节对齐                                                                                                                                                     |
  | `1`       | `INST_FAULT`           | 同步  | 取指总线返回访问错误                                                                                                                                                                          |
  | `2`       | `ILLEGAL_INST`         | 同步  | 未分配编码、保留位非零、越界寄存器或配置编号（`a16..31`、`c4..31`、`mc/vc/md 8..31`、`bind` 范围越界）、`argmax` 目的同号（`vIdx == vVal`）或未实现的 RISC-V 扩展指令                         |
  | `3`       | `SCALAR_MEM_MISALIGN`  | 同步  | RV64IM 标量 load/store 地址未自然对齐                                                                                                                                                         |
  | `4`       | `SCALAR_MEM_FAULT`     | 同步  | RV64IM 标量 load/store 总线返回访问错误                                                                                                                                                       |
  | `5`       | `CFG_VALUE_ERR`        | 同步  | 标量写配置寄存器 `1..7` 的参数越界（`mc.setx`/`vc.setx` 参数高位 `[63:5] != 0`，或 `md.setx` 步长高位 `[63:32] != 0`）                                                                        |
  | `6`       | `CFG_USAGE_ERR`        | 同步  | NPU 指令执行前配置或状态校验失败，包括操作数形状不匹配、`gather` 索引长度不足、`*.acc` 或 `DRAIN` 读取未初始化 `cS`、`vdrain*` 源 `max_row(cS) != 0`、行号或 lane 索引越界等，详见各指令章节  |
  | `7`       | `NPU_MEM_MISALIGN`     | 同步  | `Acc` 或 `Vec` 访存（含 `vload.gather`）的有效基址或绑定 `MD.stride_bytes` 未按 4 字节对齐                                                                                                    |
  | `8`       | `NPU_MEM_FAULT`        | 异步  | NPU 访存有效地址超出 `u48` / 平台范围，或外部访存总线返回错误                                                                                                                                 |
  | `9`       | `MXU_ERR`              | 异步  | 矩阵计算单元上报硬件执行错误                                                                                                                                                                  |
  | `10`      | `ECALL_STOP`           | 同步  | 执行 RV64IM `ecall`                                                                                                                                                                           |
  | `11`      | `EBREAK_STOP`          | 同步  | 执行 RV64IM `ebreak`                                                                                                                                                                          |
  | `12..31`  | `reserved`             | —     | 固定为 `0`                                                                                                                                                                                    |
]

=== 运行生命周期与异常处理

主机在 `IDLE`、`DONE` 或 `FAULT` 态下设置 `ENTRY_PC` 并向 `CTRL` 写入 `START` 后，硬件按启动状态表初始化架构状态并进入 `RUNNING` 态，从 `ENTRY_PC` 开始取指执行。程序执行 `kernel.end`（隐含 `fence.all`）并待全部在途 NPU 操作完成后，硬件进入 `DONE` 态并通知主机。

`ERR_FLAGS[7:0]` 与 `[11:10]` 为同步异常。发生同步异常时，出错指令及其程序序之后的指令不提交，不产生架构状态或内存改变；硬件置位 `ERR_FLAGS` 中对应标志并将出错指令的 `pc` 写入 `ERR_PC`（访存类同步异常同时将出错有效地址写入 `ERR_ADDR`），停止取指，待此前已提交的在途操作完成后转入 `FAULT` 态并通知主机。

`ERR_FLAGS[9:8]` 为异步异常，在 NPU 指令异步执行期间上报，不保证对应特定 `pc`（不更新 `ERR_PC`）。发生异步异常时，硬件置位 `ERR_FLAGS` 中对应标志（多个并发异常按位累积；首个 `NPU_MEM_FAULT` 在 `ERR_ADDR` 尚未记录地址时写入故障地址），停止提交后续指令，待在途操作完成后转入 `FAULT` 态并通知主机。

单条 NPU 指令同时满足多项异常条件时，按 `ILLEGAL_INST` > `CFG_VALUE_ERR` / `CFG_USAGE_ERR` > `NPU_MEM_MISALIGN` > `NPU_MEM_FAULT` 的顺序上报最高优先级项（`NPU_MEM_FAULT` 仅在地址计算阶段同步检出时参与该排序）。主机检测到 `STATUS == FAULT` 后可读取 `ERR_FLAGS`、`ERR_PC` 和 `ERR_ADDR` 定位故障，随后通过 `RESET` 或下一次 `START` 恢复运行。

== 指令分类 <classification>

本指令集按功能划分为七大类：

#manual-table(
  columns: (1.35fr, 1.45fr, 2.2fr, 2.8fr),
  caption: [指令功能分类],
)[
  | 指令类别            | 涉及寄存器类                  | 功能概述                                                      | 代表指令                                                                                             |
  | ------------------- | ----------------------------- | ------------------------------------------------------------- | ---------------------------------------------------------------------------------------------------- |
  | 标量与同步          | `Scalar`                      | 标量运算与控制流、内存同步栅栏及 kernel 结束                  | RV64IM #linebreak() `fence.mem`、`fence.all`、`kernel.end`                                           |
  | 配置与绑定          | `Scalar`、`MC`、`VC`、`MD`    | 设置共享形状与访存描述符、建立数据寄存器绑定                  | `{mc,vc,md}.seti`、`{mc,vc,md}.setx` #linebreak() `bind.{cfg,mem}`                                   |
  | 地址与访存          | 内存、`Tile`、`Acc`、`Vec`    | 由标量基址与绑定 `MD` 执行整块访存与 gather 加载              | `{t,a,v}{load,store}` #linebreak() `t{load,store}.t`、`{t,v}load.gather`                             |
  | 填充与搬运          | `Acc`、`Vec`、`Scalar`        | 寄存器填充、复制、行搬运、lane 写入与广播                     | `{a,v}{fill,fillx,copy}` #linebreak() `a{insert,extract}.row` #linebreak() `v{insert,broadcast}`     |
  | 矩阵乘、导出与量化  | `Tile`、`MatC`、`Acc`、`Vec`  | `i8` 矩阵乘/点积（`i32` 累加）、反量化导出与按行量化          | `mma`、`vmma` #linebreak() `adrain`、`vdrain` #linebreak() `aquant.rows.q8s32`、`tdequant.rows.f32`  |
  | 逐元素、广播与掩码  | `Acc`、`Vec`、`Scalar`        | `f32` 逐元素算术、融合乘加、近似特殊函数、广播与掩码          | `{a,v}op`、`{a,v}fmadd` #linebreak() `.byrow`、`.bycol` #linebreak() `amask.*`、`vmask.tail`         |
  | 归约                | `Acc`、`Vec`                  | 按行归约与向量归约（求和、最值、平方和、绝对值最大、argmax）  | `areduce.rows.*` #linebreak() `vreduce.*`                                                            |
]

== 指令空间组织 <instruction-space>

所有指令（标量与 NPU）均为定长 32 bit，由最低两位 `q[1:0]` 划分编码空间（沿用 RISC-V 象限命名）。`q = 11` 分配给 RV64IM 标量指令，`q = 00`、`01`、`10` 分配给 NPU 指令，各指令族的主操作码 `major4[31:28]` 分配见 @major-opcodes。

#manual-table(
  columns: (0.6fr, 1.3fr, 3fr),
  caption: [NPU 指令空间分配],
)[
  | `q[1:0]`  | 功能域              | 包含内容                                                                                   |
  | :-------: | ------------------- | ------------------------------------------------------------------------------------------ |
  | `00`      | 向量与逐元素运算    | `f32` 逐元素运算、向量广播、近似特殊函数、融合乘加、掩码与归约                             |
  | `01`      | 访存与数据搬运      | 矩阵和向量整块访存、gather、填充、复制、行搬运与 lane 操作                                 |
  | `10`      | 矩阵乘、量化与控制  | `major4[31:30] = 00` 为矩阵乘、导出与量化；`01` 为配置、绑定与系统同步；`10` 与 `11` 保留  |
]

== 指令格式 <encoding>

标量指令格式遵循 RV64IM 规范。所有 NPU 指令均以 `major4[31:28]` 为主操作码、以 `q[1:0]` 为空间标签，中间位段 `[27:2]` 按指令格式与 `major4` 解释。

=== 格式分类

#manual-table(
  columns: (0.55fr, 3.1fr, 3.1fr),
  caption: [NPU 指令格式],
)[
  | 格式  | 中间字段 `[27:2]`                           | 主要用途                              |
  | :---: | ------------------------------------------- | ------------------------------------- |
  | R     | `sel3 + funct3 + aux5 + src2 + src1 + dst`  | 运算、归约、gather、寄存器搬运与配置  |
  | M     | `sel3 + funct3 + uimm10 + xBase5 + D/S5`    | 整块 load / store                     |
  | I     | `sel2 + funct3 + imm16 + D5/slot5`          | 立即数填充与立即数配置写              |
  | Z     | `rsv3 + funct3 + rsv20`                     | fence 与 kernel 结束                  |
]

=== 位段布局

#rivet-format-figure(fmt-r-schema, caption: [R 格式：通用寄存器与控制指令])

#rivet-format-figure(fmt-m-schema, caption: [M 格式：整块访存])

#rivet-format-figure(fmt-i-schema, caption: [I 格式：16-bit 立即数])

#rivet-format-figure(fmt-z-schema, caption: [Z 格式：无显式操作数])

=== 选择字段与编码规则

`sel2` 与 `sel3` 分别为 2-bit 与 3-bit 选择字段，`funct3` 为 3-bit 操作选择字段，具体语义由 `q` 与 `major4` 所在指令族定义。R、M、Z 格式的 `funct3` 位于 `[24:22]`，I 格式的 `funct3` 位于 `[25:23]`。常用选择字段如下：

#manual-table(
  columns: (0.9fr, 5.7fr),
  caption: [常用选择字段],
)[
  | 字段    | 含义                                                                            |
  | ------- | ------------------------------------------------------------------------------- |
  | `dom2`  | 寄存器类选择：`00` 为 Tile、`01` 为 Acc、`11` 为 Vec，`10` 保留                 |
  | `BX`    | 第二源选择（`[25]`）：`0` 为同类寄存器 `B`，`1` 为 Scalar 寄存器 `xS`           |
  | `IS`    | 索引来源选择（`[25]`）：`0` 为 `index5` 立即数，`1` 为 Scalar 寄存器索引        |
  | `DIR`   | 广播方向（`[25]`）：`0` 为按行（`byrow`），`1` 为按列（`bycol`）                |
  | `MV`    | `DRAIN` 目标类选择（`[27]`）：`0` 为 `adrain`（Acc），`1` 为 `vdrain`（Vec）    |
  | `BM`    | `CFG_BIND` 绑定目标（`[25]`）：`0` 绑定形状（`MC`/`VC`），`1` 绑定访存（`MD`）  |
  | `fmt3`  | `MMA` 输入格式（`[27:25]`）：`000` 为 `i8`，其余保留                            |
  | `qf3`   | `QNT` 量化格式（`[27:25]`）：`000` 为 `q8s32`，其余保留                         |
]

通用编码规则如下：
- 所有标注为 `reserved` 或 `rsv*` 的位段必须置 0；非零取值属于保留编码，触发 `ILLEGAL_INST`。
- R 格式中单源或二操作数指令未使用的位段（如 `[21:12]` 或 `[21:17]`）必须置 0，否则触发 `ILLEGAL_INST`。
- 寄存器与配置编号须在对应类别的合法范围内：`Tile`、`Vec`、`Scalar` 为 `0..31`，`Acc` 为 `0..15`，`MatC` 为 `0..3`，配置寄存器 `MC`、`VC`、`MD` 为 `0..7`；越界编号触发 `ILLEGAL_INST`。
- 各指令族未列出的 `sel2`、`sel3` 与 `funct3` 取值均为保留编码，触发 `ILLEGAL_INST`。

#note[
  NPU 指令按 `q` → `major4` → `funct3` → `sel3` 分层译码；常用操作数字段位置（`dst` 在 `[6:2]`、`src1` 在 `[11:7]`、`src2` 在 `[16:12]`）在格式间保持一致，便于硬件在译码完成前读取寄存器堆。`sel3` 高位优先放置 `dom2` 或配置组选择，单比特变体位（`BX`、`IS`、`DIR`、`BM`）固定位于 `[25]`。
]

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
  | `10`  | `0011`        | 保留（矩阵与量化扩展）  | —     |
  | `10`  | `0100`        | `CFG_SETI`              | I     |
  | `10`  | `0101`        | `CFG_REG`               | R     |
  | `10`  | `0110`        | `CFG_BIND`              | R     |
  | `10`  | `0111`        | `SYS`                   | Z     |
  | `10`  | `1000..1111`  | 保留                    | —     |
]

= 标量、同步与配置 <ctrl-cfg>

本章定义系统同步与结束指令（`SYS`）以及共享配置寄存器的写入与绑定指令（`CFG_SETI`、`CFG_REG`、`CFG_BIND`），均位于 `q = 10`、`major4 = 0100..0111`。

== 标量与同步 <scalar-sync>

标量指令集采用 RV64IM（`q = 11`），其算术、逻辑、比较、分支、跳转与标量访存语义遵循 RISC-V 规范，不在本手册重复定义。RV64IM 的 `fence` 指令仅按 RISC-V 规范约束标量访存序，不等待在途 NPU 操作；标量与 NPU 之间的访存同步须使用本节定义的 `fence.mem` 或 `fence.all`。

#manual-table(
  columns: (1.1fr, 0.45fr, 4.6fr),
  caption: [同步与结束指令],
)[
  | 指令          | 格式  | 语义                                                                                                                                     |
  | :-----------: | :---: | ---------------------------------------------------------------------------------------------------------------------------------------- |
  | `fence.mem`   | Z     | 等待程序序在先的全部 NPU 访存（load、store 与 gather）完成，确保在先 load 已读完目标字节、在先 store 对后续标量访存及外部内存全局可见。  |
  | `fence.all`   | Z     | 在 `fence.mem` 语义之上，进一步等待程序序在先的全部在途 NPU 指令执行完毕且可能触发的异步异常全部收敛，再继续执行后续指令。               |
  | `kernel.end`  | Z     | 隐含 `fence.all`，待全部在途 NPU 操作完成后将 `STATUS` 置为 `DONE` 并停机通知主机。                                                      |
]

#rivet-encoding-figure(sys-schema, caption: [同步与结束格式 (SYS, Z)])

`SYS` 位于 `q = 10`、`major4 = 0111`，使用 Z 格式。`rsv3[27:25]` 与 `rsv20[21:2]` 必须置 0，`funct3 = 011..111` 为保留编码。

#example[
  设 `mc1` 配置为 `max_row = 0, max_col = 0`（即 $1 times 1$，`t0` 绑定 `mc1` 与 `md0`），`x1` 指向的字节初始为 `0x11`，`x2` 为 `0x22`：

  ```asm
  tload t0, 0(x1)
  fence.mem
  sb    x2, 0(x1)
  ```

  `t0` 的首元素读到 `0x11`，随后 `sb` 将该字节写为 `0x22`。若第一条改为 `tstore t0, 0(x1)`（`t0` 首元素为 `0x33`），`sb` 仍在 `tstore` 完成后写入，该字节最终为 `0x22`。
]

== 配置与绑定 <configuration>

共享配置寄存器分为 `MC`（`mc0..mc7`）、`VC`（`vc0..vc7`）和 `MD`（`md0..md7`）三组。编号越界（`8..31`）或保留位非零触发 `ILLEGAL_INST`；合法编码下以只读默认配置寄存器 `mc0`、`vc0` 或 `md0` 为目的的配置写指令按空操作（NOP）处理，不修改架构状态，亦不校验写入值。

#instruction-table(
  columns: (1.05fr, 0.45fr, 2.55fr, 2.35fr),
  caption: [配置与绑定指令],
)[
  | 指令        | 格式  | 操作                                          | 说明                                       |
  | :---------- | :---: | --------------------------------------------- | ------------------------------------------ |
  | `mc.seti`   | I     | `mc[K] = (imm16[4:0], imm16[12:8])`           | 立即数设置二维形状寄存器 `mcK`。           |
  | `vc.seti`   | I     | `vc[K] = imm16[4:0]`                          | 立即数设置一维长度寄存器 `vcK`。           |
  | `md.seti`   | I     | `md[K] = zext(imm16)`                         | 立即数设置访存描述符 `mdK` 步长。          |
  | `mc.setx`   | R     | `mc[K] = (x[xMaxRow][4:0], x[xMaxCol][4:0])`  | 从两个 Scalar 设置 `mcK` 最大有效行列号。  |
  | `vc.setx`   | R     | `vc[K] = x[xMaxIdx][4:0]`                     | 从 Scalar 设置 `vcK` 最大有效 lane 号。    |
  | `md.setx`   | R     | `md[K] = x[xStride][31:0]`                    | 从 Scalar 设置 `mdK` 步长。                |
  | `bind.cfg`  | R     | `cfg_id[D..D+N] = K`                          | 将连续数据寄存器绑定到 `mcK` 或 `vcK`。    |
  | `bind.mem`  | R     | `md_id[D..D+N] = K`                           | 将连续数据寄存器绑定到 `mdK`。             |
]

=== 立即数配置（`CFG_SETI`） <cfg-seti>

```asm
mc.seti  mcK, max_row, max_col
vc.seti  vcK, max_idx
md.seti  mdK, stride
```

#rivet-encoding-figure(cfg-seti-schema, caption: [立即数配置格式 (CFG_SETI, I)])

`CFG_SETI` 位于 `q = 10`、`major4 = 0100`，使用 I 格式，`funct3[25:23] = 000`（`001..111` 保留）。各配置组的 `imm16[22:7]` 解释规则如下：
- `mc.seti`（`sel2 = 00`）：按字节对齐打包，`imm16[4:0]` 为 `max_row`，`imm16[12:8]` 为 `max_col`，高保留位 `imm16[7:5]` 与 `imm16[15:13]` 须置 0。
- `vc.seti`（`sel2 = 01`）：`imm16[4:0]` 为 `max_idx`，`imm16[15:5]` 须置 0。
- `md.seti`（`sel2 = 10`）：将 `imm16` 零扩展至 32-bit 无符号整数（$[0, 65535]$）写入 `stride_bytes`。

合法编码下，`CFG_SETI` 的立即数字段取值均有效，不触发 `CFG_VALUE_ERR`。

=== 标量配置（`CFG_REG`） <cfg-reg>

```asm
mc.setx  mcK, xMaxRow, xMaxCol
vc.setx  vcK, xMaxIdx
md.setx  mdK, xStride
```

#rivet-encoding-figure(cfg-reg-schema, caption: [标量配置格式 (CFG_REG, R)])

`CFG_REG` 位于 `q = 10`、`major4 = 0101`，使用 R 格式，`sel3 = {sel2, 0}`（`[25]` 须置 0），`funct3 = 000`（`001..111` 保留），`rsv5[21:17]` 须置 0。写入 `1..7` 号配置寄存器时的参数校验与行为如下：
- `mc.setx`（`sel2 = 00`）与 `vc.setx`（`sel2 = 01`）：按完整 64-bit 值校验 `x[xMaxRow][63:5] == 0`、`x[xMaxCol][63:5] == 0` 或 `x[xMaxIdx][63:5] == 0`（即取值落在 $[0, 31]$），否则触发 `CFG_VALUE_ERR`；通过后写入低 5 位。`vc.setx` 的 `B5[16:12]` 须置 0。
- `md.setx`（`sel2 = 10`）：校验 `x[xStride][63:32] == 0`，否则触发 `CFG_VALUE_ERR`；通过后将 `x[xStride][31:0]` 写入 `stride_bytes`。`B5[16:12]` 须置 0。

=== 寄存器绑定（`CFG_BIND`） <cfg-bind>

```asm
bind.cfg  {t,a}D,   mcK[, N]
bind.cfg  vD,       vcK[, N]
bind.mem  {t,a,v}D, mdK[, N]
```

#rivet-encoding-figure(cfg-bind-schema, caption: [寄存器绑定格式 (CFG_BIND, R)])

`CFG_BIND` 位于 `q = 10`、`major4 = 0110`，使用 R 格式，`funct3 = 000`（`001..111` 保留），`rsv5[21:17]` 须置 0。`bind.cfg`（`BM = 0`）与 `bind.mem`（`BM = 1`）将从 `D` 起的连续数据寄存器 `D .. D + N` 绑定到配置寄存器 `K`（$0 <= K <= 7$），省略 `N` 时默认为 `0`（仅绑定单个寄存器 `D`）。`K >= 8` 或 `D + N` 超出对应寄存器类编号上限（`Tile` 与 `Vec` 为 31，`Acc` 为 15）均属保留编码，触发 `ILLEGAL_INST`。

#example[
  配置一块 $16 times 32$ 的行主序矩阵视图（步长存放在 `xStride`），并将 `t0..t3` 绑定到该视图：

  ```asm
  mc.seti   mc1, 15, 31     # max_row = 15, max_col = 31 (16x32)
  md.setx   md1, xStride
  bind.cfg  t0, mc1, 3      # t0..t3 -> mc1 (16x32)
  bind.mem  t0, md1, 3      # t0..t3 -> md1 (stride = xStride)
  ```
]

= 地址与访存 <memory>

本章定义位于 `q = 01`、`major4 = 0000`（`MEM`）的 NPU 访存指令，包括二维矩阵与一维向量的整块读写、Tile 转置读写及基于索引向量的 gather 加载。访存指令由标量寄存器 `xBase` 提供内存基址，结合目标或源寄存器绑定的 `MC`/`VC`（有效区域）与 `MD`（字节步长）计算元素地址，且不修改 `xBase` 与绑定配置。NPU 与标量访存之间的内存序见 @memory-model。

#instruction-table(
  columns: (1.2fr, 0.45fr, 2.2fr, 2.65fr),
  caption: [地址与访存指令],
)[
  | 指令            | 格式  | 操作                           | 说明                                                         |
  | :-------------- | :---: | ------------------------------ | ------------------------------------------------------------ |
  | `{t,a}load`     | M     | `D[i,j] = memory[addr(i,j)]`   | 以 `xBase + offset` 与绑定 `MD` 加载 Tile 或 Acc 有效区域。  |
  | `{t,a}store`    | M     | `memory[addr(i,j)] = S[i,j]`   | 将 Tile 或 Acc 有效区域写回内存。                            |
  | `tload.t`       | M     | `D[i,j] = memory[addr(j,i)]`   | 转置加载 Tile 有效区域（行列交换）。                         |
  | `tstore.t`      | M     | `memory[addr(j,i)] = S[i,j]`   | 转置写回 Tile 有效区域（行列交换）。                         |
  | `vload`         | M     | `D[j] = memory[addr(j)]`       | 以 `xBase + offset` 与绑定 `MD` 加载 Vec 有效区域。          |
  | `vstore`        | M     | `memory[addr(j)] = S[j]`       | 将 Vec 有效区域写回内存。                                    |
  | `tload.gather`  | R     | `D[i,j] = memory[gaddr(i,j)]`  | 以 Vec 索引向量 gather 加载到 Tile 行。                      |
  | `vload.gather`  | R     | `D[j] = memory[gaddr(j)]`      | 以 Vec 索引向量 gather 加载到 Vec。                          |
]

== 矩阵与向量整块访存 <mem-block>

```asm
tload    tD, offset(xBase)
tstore   tS, offset(xBase)
tload.t  tD, offset(xBase)
tstore.t tS, offset(xBase)

aload    aD, offset(xBase)
astore   aS, offset(xBase)

vload    vD, offset(xBase)
vstore   vS, offset(xBase)
```

#rivet-encoding-figure(mem-block-schema, caption: [整块访存格式 (MEM, M)])

整块访存使用 M 格式，`q = 01`、`major4 = 0000`，`sel3 = {dom2, 0}`（`[25]` 须置 0，`dom2 = 10` 保留）。`funct3` 取 `000`（load）、`001`（store）、`100`（`tload.t`，仅 `dom2 = 00` 合法）或 `101`（`tstore.t`，仅 `dom2 = 00` 合法）；`funct3[2]` 为转置标志，`dom2 != 00` 配合 `100` 或 `101` 触发 `ILLEGAL_INST`。整块访存的有效基址定义为：

$ "eff_addr" = x["xBase"] + (op("zext")("uimm10") << "shift") $

`uimm10[21:12]` 为范围 $[0, 1023]$ 的无符号立即数，左移量 `shift` 由寄存器类决定：

#manual-table(
  columns: (0.8fr, 0.6fr, 1.35fr, 1.7fr, 1.75fr),
  caption: [整块访存偏移倍增规则],
)[
  | 寄存器类  | `dom2`  | 倍增系数             | 字节偏移范围     | 汇编示例                 |
  | --------- | :-----: | :------------------: | ---------------- | ------------------------ |
  | Tile      | `00`    | `× 32 B`（`<< 5`）   | `[0, 32736]` B   | `tload t1, 1024(xW)`     |
  | Acc       | `01`    | `× 128 B`（`<< 7`）  | `[0, 130944]` B  | `astore a0, 4096(xOut)`  |
  | Vec       | `11`    | `× 4 B`（`<< 2`）    | `[0, 4092]` B    | `vload v1, 128(xS)`      |
]

汇编操作数 `offset` 为字节偏移量，须落在上表范围内且为倍增系数的整数倍，编码为 `uimm10 = offset >> shift`；零偏移可写作 `0(xBase)` 或 `(xBase)`。

#note[
  10-bit 无符号偏移经按类倍增后，可从同一基址寻址连续 32 个满尺寸块的起点（Tile 1 KiB、Acc 4 KiB、Vec 128 B）。
]

所有访存地址均按 64-bit 无符号整数计算。对 `Tile` 和 `Acc` 二维内存视图（`elem_bytes` 对 `Tile` 为 1，对 `Acc` 为 4），元素字节地址定义为：

$
  op("addr")(i,j) = "eff_addr" + i dot op("zext64")("stride_bytes") + j dot "elem_bytes"
$

对 `Vec` 一维内存视图，元素字节地址为：

$ op("addr")(j) = "eff_addr" + j dot op("zext64")("stride_bytes") $

矩阵整块 load / store 遍历有效区域：

```text
load:
    for 0 <= i <= max_row(D):
        for 0 <= j <= max_col(D):
            D[i,j] ← memory[addr(i,j)]

store:
    for 0 <= i <= max_row(S):
        for 0 <= j <= max_col(S):
            memory[addr(i,j)] ← S[i,j]
```

向量整块 load / store 遍历有效 lane：

```text
load:
    for 0 <= j <= max_idx(D):
        D[j] ← memory[addr(j)]

store:
    for 0 <= j <= max_idx(S):
        memory[addr(j)] ← S[j]
```

`Acc` 和 `Vec` 访存要求有效基址 `eff_addr` 与绑定 `MD.stride_bytes` 均为 4 字节对齐，否则触发 `NPU_MEM_MISALIGN`。

=== 转置 <transpose>

`tload.t`（`funct3 = 100`）与 `tstore.t`（`funct3 = 101`）仅定义于 `Tile` 类（`dom2 = 00`），访存时交换行列坐标：

```text
tload.t:
    for 0 <= i <= max_row(tD):
        for 0 <= j <= max_col(tD):
            tD[i,j] ← memory[addr(j,i)]

tstore.t:
    for 0 <= i <= max_row(tS):
        for 0 <= j <= max_col(tS):
            memory[addr(j,i)] ← tS[i,j]
```

转置访问在内存中覆盖 `max_col(t) + 1` 行，每行连续访问 `max_row(t) + 1` 字节。

== Gather 加载 <mem-gather>

```asm
tload.gather  tD, (xBase), vIdx
vload.gather  vD, (xBase), vIdx
```

#rivet-encoding-figure(mem-gather-schema, caption: [Gather 访存格式 (MEM, R)])

Gather 加载使用 R 格式，`q = 01`、`major4 = 0000`、`funct3 = 010`（`011`、`110`、`111` 保留），`sel3 = {dom2, 0}` 仅支持 `Tile`（`dom2 = 00`）与 `Vec`（`dom2 = 11`），`rsv5[21:17]` 须置 0。

`vIdx` 为 `Vec` 索引向量，每个有效 lane 按无符号 32-bit（`u32`）解释；绑定 `MD.stride_bytes` 按无符号 32-bit（`u32`）解释。`vload.gather` 还要求 `x[xBase]` 与绑定 `MD.stride_bytes` 均为 4 字节对齐，否则触发 `NPU_MEM_MISALIGN`。

Gather 加载要求索引向量有效长度不少于本次访存条目数，否则触发 `CFG_USAGE_ERR`：
- `tload.gather`：要求 $op("max_idx")("vIdx") >= op("max_row")("tD")$。
- `vload.gather`：要求 $op("max_idx")("vIdx") >= op("max_idx")("vD")$。

`tload.gather` 的元素地址按 64-bit 无符号算术计算：

$
  op("gaddr")(i,j) = x["xBase"] + op("zext64")("vIdx"[i]) dot op("zext64")("stride_bytes") + j
$

```text
for 0 <= i <= max_row(tD):
    for 0 <= j <= max_col(tD):
        tD[i,j] ← memory[gaddr(i,j)]
```

`vload.gather` 的元素地址按 64-bit 无符号算术计算：

$
  op("gaddr")(j) = x["xBase"] + op("zext64")("vIdx"[j]) dot op("zext64")("stride_bytes")
$

```text
for 0 <= j <= max_idx(vD):
    vD[j] ← memory[gaddr(j)]
```

#example[
  以下示例演示 Embedding 查表：`v1` 保存 32 个 `u32` token ID（绑定默认 `vc0`），`xEmb` 与 `xScl` 分别指向 embedding 表与行 scale 表基址：

  ```asm
  vload        v1, 0(xIds)           # md0: stride = 4B，连续加载 32 个 token ID
  tload.gather t0, (xEmb), v1        # md1: stride = hidden_dim
  vload.gather v2, (xScl), v1        # md0: stride = 4B
  ```
]

= 填充与搬运 <data-movement>

本章定义 Acc 与 Vec 的填充、复制、行搬运、lane 写入及广播指令，均位于 `q = 01`、`major4 = 0001..0011`。`fill` 将 BF16 立即数扩展为 `f32` 位模式，其余指令均按原始 32-bit 位模式搬运数据。

#instruction-table(
  columns: (1.45fr, 0.45fr, 2.2fr, 2.55fr),
  caption: [填充与搬运指令],
)[
  | 指令            | 格式  | 操作                       | 说明                                                   |
  | :-------------: | :---: | -------------------------- | ------------------------------------------------------ |
  | `{a,v}fill`     | I     | `D[p] = bf16_to_f32(imm)`  | 将 BF16 立即数扩展为 `f32` 填入 Acc 或 Vec 有效区域。  |
  | `{a,v}fillx`    | R     | `D[p] = x[xS][31:0]`       | 用 Scalar 低 32 bit 原始位模式填充有效区域。           |
  | `{a,v}copy`     | R     | `D[p] = S[p]`              | 复制同类 Acc 或 Vec 的有效数据。                       |
  | `ainsert.row`   | R     | `D[rd,j] = S[j]`           | 将 Vec 写入 Acc 的指定行。                             |
  | `aextract.row`  | R     | `D[j] = S[rs,j]`           | 从 Acc 指定行提取到 Vec。                              |
  | `vinsert`       | R     | `D[lane] = x[xS][31:0]`    | 将 Scalar 低 32 bit 写入 Vec 的指定 lane。             |
  | `vbroadcast`    | R     | `D[j] = S[lane]`           | 将源 Vec 的指定 lane 广播到目的有效区域。              |
]

== 填充指令 <fill-instr>

```asm
{a,v}fill   D, imm
{a,v}fillx  D, xS
```

#rivet-encoding-figure(
  fill-instr-schema,
  caption: [立即数填充格式 (FILL_IMM, I)],
)

#rivet-encoding-figure(
  reg-move-schema,
  caption: [寄存器填充与复制格式 (REG_MOVE, R)],
)

`FILL_IMM`（`q = 01`、`major4 = 0001`，I 格式）的 `funct3[25:23] = 000`（`001..111` 保留）；`REG_MOVE`（`q = 01`、`major4 = 0010`，R 格式）由 `funct3` 选择 `fillx`（`000`）或 `copy`（`001`，见 @copy-instr），`010..111` 保留，且 `[25]` 与 `rsv10[21:12]` 须置 0。两者的 `dom2` 取 `01`（Acc）或 `11`（Vec），`00` 与 `10` 保留。

- `{a,v}fill`：将 `imm16` 按 BF16 位模式零扩展并左移 16 bit 得到 32-bit `f32` 位模式（`zext(imm16) << 16`），按原始位模式写入（不规范化 NaN）；汇编操作数 `imm` 可写为 BF16 可精确表示的浮点字面量或 16-bit 原始位模式。
- `{a,v}fillx`：取 `x[xS][31:0]` 原始位模式写入目的有效区域。

#note[
  BF16 与 `f32` 具有相同的 1-bit 符号位与 8-bit 指数位，常用浮点常数（$plus.minus 0$、$plus.minus 1$、$plus.minus 0.5$、$plus.minus infinity$ 等）均可由 BF16 精确表示。
]

```text
matrix:
    for 0 <= i <= max_row(D):
        for 0 <= j <= max_col(D):
            D[i,j] ← value

vector:
    for 0 <= j <= max_idx(D):
        D[j] ← value
```

== 复制指令 <copy-instr>

```asm
{a,v}copy D, S
```

`{a,v}copy` 位于 `REG_MOVE`（`funct3 = 001`，格式见 @fill-instr），按位复制同类源寄存器的有效区域至目的寄存器，要求源与目的有效形状一致（`max_row`/`max_col` 或 `max_idx` 相等），否则触发 `CFG_USAGE_ERR`。

```text
matrix:
    for 0 <= i <= max_row(D):
        for 0 <= j <= max_col(D):
            D[i,j] ← S[i,j]

vector:
    for 0 <= j <= max_idx(D):
        D[j] ← S[j]
```

#example[
  将 `a0` 和 `a1` 绑定到同一形状配置寄存器，再把 `a0` 的有效元素复制到 `a1`：

  ```asm
  bind.cfg a0, mc1, 1
  acopy    a1, a0
  ```
]

== Acc 与 Vec 行搬运 <row-move-acc>

```asm
ainsert.row  aD[rd],   vS
ainsert.row  aD[xIdx], vS
aextract.row vD,       aS[rs]
aextract.row vD,       aS[xIdx]
```

行搬运与 lane 操作（见 @lane-move）共用 `ROW_LANE_MOVE`（`q = 01`、`major4 = 0011`，R 格式）；`rsv2[27:26]` 与 `rsv5[21:17]` 须置 0，`IS` 选择索引来源，`funct3 = 100..111` 保留。

#rivet-encoding-figure(
  row-lane-move-schema,
  caption: [行搬运与 lane 操作格式 (ROW_LANE_MOVE, R)],
)

#manual-table(
  columns: (0.65fr, 2.35fr, 0.8fr, 0.8fr, 1.0fr),
  caption: [ROW_LANE_MOVE 操作编码],
)[
  | `funct3`  | 指令                       | `dst`  | `src1`  | `index5`   |
  | --------- | -------------------------- | ------ | ------- | ---------- |
  | `000`     | `ainsert.row aD[rd], vS`   | Acc    | Vec     | 目的行     |
  | `001`     | `aextract.row vD, aS[rs]`  | Vec    | Acc     | 源行       |
  | `010`     | `vinsert vD[lane], xS`     | Vec    | Scalar  | 目的 lane  |
  | `011`     | `vbroadcast vD, vS[lane]`  | Vec    | Vec     | 源 lane    |
]

`IS = 0` 时使用 5-bit 无符号立即数 `index5`；`IS = 1` 时使用标量寄存器 `xIdx` 的完整 64-bit 无符号值 `x[xIdx]`。`ainsert.row` 与 `aextract.row` 在 Vec 与 Acc 指定行之间按位搬运数据，要求 `max_idx(v) == max_col(a)` 且行号不大于对应 `Acc` 的 `max_row(a)`，否则触发 `CFG_USAGE_ERR`。

```text
ainsert.row:
    for 0 <= j <= max_col(aD):
        aD[rd,j] ← vS[j]

aextract.row:
    for 0 <= j <= max_col(aS):
        vD[j] ← aS[rs,j]
```

`ainsert.row` 仅修改 `aD` 的第 `rd` 行，其余行与有效区域之外的物理元素保持原值。

== Vec lane 操作 <lane-move>

```asm
vinsert    vD[lane],  xS
vinsert    vD[xLane], xS
vbroadcast vD,        vS[lane]
vbroadcast vD,        vS[xLane]
```

`vinsert`（`funct3 = 010`）与 `vbroadcast`（`funct3 = 011`）共用 `ROW_LANE_MOVE` 编码（见 @row-move-acc），`IS = 0` 时使用 5-bit 无符号立即数 `index5`，`IS = 1` 时使用完整 64-bit 无符号值 `x[xLane]`。

`vinsert` 将 `x[xS][31:0]` 写入 `vD` 的指定 lane，要求 `lane <= max_idx(vD)`；`vbroadcast` 将 `vS[lane]` 广播到 `vD` 的有效区域，要求 `lane <= max_idx(vS)`。索引越界触发 `CFG_USAGE_ERR`。

```text
vinsert:
    vD[lane] ← x[xS][31:0]

vbroadcast:
    for 0 <= j <= max_idx(vD):
        vD[j] ← vS[lane]
```

`vinsert` 仅更新 `vD` 的第 `lane` 个元素，其余元素保持原值。

= 矩阵乘、导出与量化 <matrix>

本章定义位于 `q = 10`、`major4 = 0000..0010` 的矩阵计算与量化指令，包括 `i8` 矩阵乘与点积（`MMA`）、`MatC` 累加器导出（`DRAIN`）以及 Acc 与 Tile 之间的按行量化和反量化（`QNT`）。

#instruction-table(
  columns: (1.35fr, 0.45fr, 2.5fr, 2.35fr),
  caption: [矩阵乘、导出与量化指令],
)[
  | 指令                 | 格式  | 操作                                                                                 | 说明                                                |
  | :------------------: | :---: | ------------------------------------------------------------------------------------ | --------------------------------------------------- |
  | `mma.nt.zero`        | R     | $"cD"[m,n] = sum_k "tA"[m,k] times "tB"[n,k]$                                        | `i8` 矩阵乘，写入 `i32` `cD` 并记录维度 $(M, N)$。  |
  | `mma.nt.acc`         | R     | $"cD"[m,n] += sum_k "tA"[m,k] times "tB"[n,k]$                                       | `i8` 矩阵乘，累加到已初始化的 `cD`。                |
  | `vmma.nt.zero`       | R     | $"cD"[0,n] = sum_k "tA"[r,k] times "tB"[n,k]$                                        | Tile 行点积，写入 `cD` 并记录维度 $(1, N)$。        |
  | `vmma.nt.acc`        | R     | $"cD"[0,n] += sum_k "tA"[r,k] times "tB"[n,k]$                                       | Tile 行点积，累加到已初始化的 `cD`。                |
  | `adrain`             | R     | $"aD"[i,j] = op("f32")("cS"[i,j]) times "vRow"[i] times "vCol"[j]$                   | 将 `cS` 反量化导出为 `f32` 写入 `Acc`。             |
  | `adrain.add`         | R     | $"aD"[i,j] += op("f32")("cS"[i,j]) times "vRow"[i] times "vCol"[j]$                  | 将 `cS` 反量化导出为 `f32` 并累加到 `Acc`。         |
  | `adrain.f32`         | R     | $"aD"[i,j] = op("f32")("cS"[i,j])$                                                   | 将 `cS` 无 scale 转为 `f32` 导出至 `Acc`。          |
  | `vdrain`             | R     | $"vD"[j] = op("f32")("cS"[0,j]) times op("decode_scalar")("xRow") times "vCol"[j]$   | 将 1 行 `cS` 反量化导出为 `f32` 写入 `Vec`。        |
  | `vdrain.add`         | R     | $"vD"[j] += op("f32")("cS"[0,j]) times op("decode_scalar")("xRow") times "vCol"[j]$  | 将 1 行 `cS` 反量化导出为 `f32` 并累加到 `Vec`。    |
  | `vdrain.f32`         | R     | $"vD"[j] = op("f32")("cS"[0,j])$                                                     | 将 1 行 `cS` 无 scale 转为 `f32` 导出至 `Vec`。     |
  | `aquant.rows.q8s32`  | R     | $"tD"[i,j] = op("quant_q8s32")("aS"[i,j], "vScale"[i])$                              | 按行将 Acc 量化为 `q8s32` Tile。                    |
  | `tdequant.rows.f32`  | R     | $"aD"[i,j] = op("f32")("tS"[i,j]) times "vScale"[i]$                                 | 按行将 Tile 反量化为 `f32` Acc。                    |
]

== 矩阵乘与点积（`MMA`）

`MMA` 位于 `q = 10`、`major4 = 0000`，使用 R 格式。`fmt3[27:25] = 000` 选择 `i8` 输入，其余保留；`funct3 = 100..111` 保留；`mma.nt.*` 指令的 `row5[21:17]` 须置 0。

#rivet-encoding-figure(mma-schema, caption: [矩阵乘与点积格式 (MMA, R)])

#manual-table(
  columns: (0.9fr, 0.9fr, 3.6fr),
  caption: [矩阵乘与点积操作数],
)[
  | 操作数     | 寄存器类  | 作用                                                  |
  | ---------- | --------- | ----------------------------------------------------- |
  | `tA`       | Tile      | `mma` 的左操作数（`i8`），形状 $M times K$            |
  | `tA[row]`  | Tile      | `vmma` 的 Tile 行输入（`i8`），形状 $1 times K$       |
  | `tB`       | Tile      | `mma` 或 `vmma` 的右操作数（`i8`），形状 $N times K$  |
  | `cD`       | MatC      | 目的矩阵累加器 `c0..c3`（`4..31` 为保留编码）         |
]

#manual-table(
  columns: (1fr, 4fr),
  caption: [矩阵乘与点积数学形式],
)[
  | 形式       | 运算                                         |
  | ---------- | -------------------------------------------- |
  | `mma.nt`   | $D_(i,j) = sum_(k=0)^(K-1) A_(i,k) B_(j,k)$  |
  | `vmma.nt`  | $D_(0,j) = sum_(k=0)^(K-1) A_k B_(j,k)$      |
]

#note[
  `nt` 形式计算 $A_(M times K) (B_(N times K))^top -> D_(M times N)$：右操作数 `tB` 以 $N times K$ 存放在 Tile 中，每一行对应一个输出通道的 $K$ 维权重向量。
]

=== `mma.nt.zero` 和 `mma.nt.acc` <matrix-mma>

```asm
mma.nt.zero cD, tA, tB
mma.nt.acc  cD, tA, tB
```

要求 $op("max_col")("tA") = op("max_col")("tB")$，否则触发 `CFG_USAGE_ERR`。令有效维度 $M = op("max_row")("tA") + 1$、$N = op("max_row")("tB") + 1$、$K = op("max_col")("tA") + 1$。

`mma.nt.zero` 将 `cD` 置为 `valid = 1`，记录 `max_row(cD) = max_row(tA)`、`max_col(cD) = max_row(tB)`，并覆盖写入乘积结果。`mma.nt.acc` 要求 `valid(cD) == 1` 且 `max_row(cD) == max_row(tA)`、`max_col(cD) == max_row(tB)`（否则触发 `CFG_USAGE_ERR`），将乘积按 32-bit 截断回绕（`wrap32`）累加至 `cD`。

```text
for 0 <= i <= max_row(tA):
    for 0 <= j <= max_row(tB):
        partial ← 0
        for 0 <= k <= max_col(tA):
            partial ← partial + sext(tA[i,k]) × sext(tB[j,k])
        if zero:
            cD[i,j] ← partial
        else:
            cD[i,j] ← wrap32(cD[i,j] + partial)
```

#note[
  `c0..c3` 相互独立，软件可对单个 `cD` 沿 $K$ 维连续累加，也可在多个 `MatC` 寄存器之间交错累加。
]

=== `vmma.nt.zero` 和 `vmma.nt.acc` <matrix-vmma-nt>

```asm
vmma.nt.zero cD, tA[row], tB
vmma.nt.acc  cD, tA[row], tB
```

左操作数为 `tA` 的第 `row` 行（5-bit 无符号立即数），要求 `row <= max_row(tA)` 且 $op("max_col")("tA") = op("max_col")("tB")$，否则触发 `CFG_USAGE_ERR`。令 $N = op("max_row")("tB") + 1$、$K = op("max_col")("tA") + 1$。

`vmma.nt.zero` 将 `cD` 置为 `valid = 1`，记录 `max_row(cD) = 0`、`max_col(cD) = max_row(tB)`，写入第 0 行结果。`vmma.nt.acc` 要求 `valid(cD) == 1` 且 `max_row(cD) == 0`、`max_col(cD) == max_row(tB)`，否则触发 `CFG_USAGE_ERR`。

```text
for 0 <= j <= max_row(tB):
    partial ← 0
    for 0 <= k <= max_col(tA):
        partial ← partial + sext(tA[row,k]) × sext(tB[j,k])
    if zero:
        cD[0,j] ← partial
    else:
        cD[0,j] ← wrap32(cD[0,j] + partial)
```

== 累加器导出（`DRAIN`） <matrix-drain>

```asm
adrain      aD, cS, vRow, vCol
adrain.add  aD, cS, vRow, vCol
adrain.f32  aD, cS

vdrain      vD, cS, xRow, vCol
vdrain.add  vD, cS, xRow, vCol
vdrain.f32  vD, cS
```

#rivet-encoding-figure(drain-schema, caption: [累加器导出格式 (DRAIN, R)])

`DRAIN` 位于 `q = 10`、`major4 = 0001`，使用 R 格式。`MV[27]` 选择目标类为 `Acc`（`0`）或 `Vec`（`1`），`rsv2[26:25]` 与 `rsv3[21:19]` 须置 0，`cS2[18:17]` 指定源寄存器 `c0..c3`，`funct3 = 011..111` 保留。`adrain.f32` 与 `vdrain.f32` 的 `Row5` 与 `vCol5` 字段须置 0。

`DRAIN` 指令读取 `cS` 中的 `i32` 累加结果，经反量化或无 scale 转换得到 `f32` 后写入 `Acc` 或 `Vec`；导出操作不改变 `cS` 的数据、`valid` 标志与有效边界。所有变体均须满足以下条件，否则触发 `CFG_USAGE_ERR`：
- 均要求 `valid(cS) == 1`。
- `adrain*`（`MV = 0`）：要求 `max_row(aD) == max_row(cS)`、`max_col(aD) == max_col(cS)`；`adrain` 与 `adrain.add` 还要求 `max_idx(vRow) == max_row(cS)`、`max_idx(vCol) == max_col(cS)`。
- `vdrain*`（`MV = 1`）：要求 `max_row(cS) == 0`、`max_idx(vD) == max_col(cS)`；`vdrain` 与 `vdrain.add` 还要求 `max_idx(vCol) == max_col(cS)`。

合法 `funct3` 编码语义如下：
- `adrain`（`000`）与 `adrain.add`（`001`）：先将 `cS[i,j]` 转为 `f32`，依次乘 `vRow[i]` 与 `vCol[j]`（两次乘法分别 RNE 舍入）；`.add` 再按 `f32` RNE 累加至 `aD[i,j]` 原值。

```text
for 0 <= i <= max_row(aD):
    for 0 <= j <= max_col(aD):
        t   ← round_f32(f32(cS[i,j]) × vRow[i])
        val ← round_f32(t × vCol[j])
        if add:
            aD[i,j] ← round_f32(aD[i,j] + val)
        else:
            aD[i,j] ← val
```

- `vdrain`（`000`）与 `vdrain.add`（`001`）：行 scale 取 `sRow = decode_scalar(xRow)`，其余与 `adrain` 相同，`.add` 将结果按 `f32` RNE 累加至 `vD[j]` 原值。

```text
sRow ← decode_scalar(xRow)
for 0 <= j <= max_idx(vD):
    t   ← round_f32(f32(cS[0,j]) × sRow)
    val ← round_f32(t × vCol[j])
    if add:
        vD[j] ← round_f32(vD[j] + val)
    else:
        vD[j] ← val
```

- `adrain.f32` 与 `vdrain.f32`（`010`）：无 scale 转为 `f32`（`round_f32(f32(cS[...]))`）并写入目的寄存器。

#example[
  跨 $K$ 分组量化时，可交替使用 `c0`、`c1` 与 `adrain.add` 将各组反量化结果直接累加到同一 `f32` 目标寄存器 `a0`：

  ```asm
  # Group 0 -> c0，覆盖初始化 a0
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

```asm
aquant.rows.q8s32 tD, aS, vScale
tdequant.rows.f32 aD, tS, vScale
```

#rivet-encoding-figure(qnt-schema, caption: [量化与反量化格式 (QNT, R)])

`QNT` 位于 `q = 10`、`major4 = 0010`，使用 R 格式，`rsv5[21:17]` 须置 0。`qf3[27:25] = 000` 选择 `q8s32`，`funct3[24:22]` 取 `000` 选择 `aquant.rows.q8s32`、取 `001` 选择 `tdequant.rows.f32`，其余编码保留。

`aquant.rows.q8s32` 将 `aS` 按 `f32` 解释，用每行 scale `vScale[i]` 量化为 `i8` 写入 `tD[i,:]`；`tdequant.rows.f32` 将 `tS` 按 `i8` 解释，按行反量化为 `f32` 写入 `aD[i,:]`。两者均要求目的与源有效行列边界一致，且 `max_idx(vScale) == max_row(S)`，否则触发 `CFG_USAGE_ERR`。

对第 $i$ 行的有效元素 $x_j = "aS"[i,j]$（令 $s = "vScale"[i]$），`q8s32` 量化函数定义如下：

$ op("quant_q8s32")(x_j, s) = op("sat_rne")(op("div_f32")(x_j, s)) $

其中 `div_f32` 按 IEEE 754 `f32` 除法（RNE 舍入）求商，`sat_rne` 将商按 RNE 舍入到整数并饱和到 $[-127, 127]$：若商为 NaN（包括 $0 \/ 0$ 或任一输入为 NaN），结果为 `0`；若商为 $plus.minus infinity$（例如非零有限数除以 $plus.minus 0$），按符号饱和到 `+127` 或 `-127`。

`tdequant.rows.f32` 按 RNE 舍入计算：

$ "aD"[i,j] = op("round_f32")(op("f32")("tS"[i,j]) times "vScale"[i]) $

= 逐元素运算、广播与掩码 <elementwise>

本章定义位于 `q = 00`、`major4 = 0000..0100` 的 `f32` 二元逐元素运算、向量广播、一元操作与近似特殊函数、融合乘加及掩码填充指令。同类操作数须具有相同的有效形状，否则触发 `CFG_USAGE_ERR`。`E_BIN`、`E_BCAST`、`E_UNARY` 与 `E_FMA` 助记符中的 `.f32` 后缀默认省略，亦可显式书写（如 `aadd.f32`、`vfmadd.f32`）。通用 `f32` 舍入与 NaN 规则见 @numeric-rules。

== 二元逐元素运算（`E_BIN`） <elementwise-ops>

```asm
aop{.f32}   aD, aA, aB
aopx{.f32}  aD, aA, xS
vop{.f32}   vD, vA, vB
vopx{.f32}  vD, vA, xS
```

#rivet-encoding-figure(e-bin-schema, caption: [二元逐元素运算格式 (E_BIN, R)])

`E_BIN` 位于 `q = 00`、`major4 = 0000`，使用 R 格式。`dom2` 取 `01`（Acc）或 `11`（Vec），`00` 与 `10` 保留；`BX` 选择第二源为同类寄存器 `B`（`0`）或 Scalar 寄存器 `xS`（`1`，低 32 bit 按 `f32` 解释）；`funct3 = 101..111` 保留；`rsv5[21:17]` 须置 0。

#instruction-table(caption: [Acc 与 Vec 二元逐元素指令])[
  | 指令            | 格式  | 操作                     | 说明                      |
  | :-------------: | :---: | ------------------------ | ------------------------- |
  | `{a,v}add{,x}`  | R     | `D[p] = A[p] + B/s`      | 逐元素加法。              |
  | `{a,v}sub{,x}`  | R     | `D[p] = A[p] - B/s`      | 逐元素减法。              |
  | `{a,v}mul{,x}`  | R     | `D[p] = A[p] × B/s`      | 逐元素乘法。              |
  | `{a,v}min{,x}`  | R     | `D[p] = min(A[p], B/s)`  | 逐元素取小（`minNum`）。  |
  | `{a,v}max{,x}`  | R     | `D[p] = max(A[p], B/s)`  | 逐元素取大（`maxNum`）。  |
]

上表记号 `s` 表示 `decode_scalar(xS)`，各形式语义如下：

```text
matrix (aop):
    for 0 <= i <= max_row(D):
        for 0 <= j <= max_col(D):
            D[i,j] ← op(A[i,j], B[i,j])

vector (vop):
    for 0 <= j <= max_idx(D):
        D[j] ← op(A[j], B[j])

scalar (opx):
    s ← decode_scalar(xS)
    D[p] ← op(A[p], s)
```

== 向量广播（`E_BCAST`） <elementwise-bcast>

```asm
aopv.byrow{.f32} aD, aA, vS
aopv.bycol{.f32} aD, aA, vS
```

#rivet-encoding-figure(e-bcast-schema, caption: [向量广播格式 (E_BCAST, R)])

`E_BCAST` 位于 `q = 00`、`major4 = 0001`，使用 R 格式。`rsv2[27:26]` 与 `rsv5[21:17]` 须置 0，`DIR` 选择按行（`0`）或按列（`1`）广播，`funct3` 选择 `add`（`000`）、`sub`（`001`）或 `mul`（`010`），`011..111` 保留。目的 `aD` 与源 `aA` 须为有效形状相同的 `Acc` 寄存器，向量源 `vS` 为 `Vec` 寄存器：`.byrow` 要求 `max_idx(vS) == max_row(aD)`，`.bycol` 要求 `max_idx(vS) == max_col(aD)`，不满足触发 `CFG_USAGE_ERR`。

#instruction-table(
  columns: (1.2fr, 0.45fr, 2.0fr, 2.15fr),
  caption: [向量广播指令],
)[
  | 指令           | 格式  | 操作                      | 说明                |
  | :------------: | :---: | ------------------------- | ------------------- |
  | `aaddv.byrow`  | R     | `D[i,j] = A[i,j] + S[i]`  | 向量按行广播加法。  |
  | `asubv.byrow`  | R     | `D[i,j] = A[i,j] - S[i]`  | 向量按行广播减法。  |
  | `amulv.byrow`  | R     | `D[i,j] = A[i,j] × S[i]`  | 向量按行广播乘法。  |
  | `aaddv.bycol`  | R     | `D[i,j] = A[i,j] + S[j]`  | 向量按列广播加法。  |
  | `asubv.bycol`  | R     | `D[i,j] = A[i,j] - S[j]`  | 向量按列广播减法。  |
  | `amulv.bycol`  | R     | `D[i,j] = A[i,j] × S[j]`  | 向量按列广播乘法。  |
]

```text
byrow:
    for 0 <= i <= max_row(D):
        for 0 <= j <= max_col(D):
            D[i,j] ← op(A[i,j], S[i])

bycol:
    for 0 <= i <= max_row(D):
        for 0 <= j <= max_col(D):
            D[i,j] ← op(A[i,j], S[j])
```

== 一元操作与近似特殊函数（`E_UNARY`） <elementwise-approx>

```asm
{a,v}abs{.f32}           D, S
{a,v}neg{.f32}           D, S
{a,v}exp2.approx{.f32}   D, S
{a,v}rcp.approx{.f32}    D, S
{a,v}rsqrt.approx{.f32}  D, S
```

#rivet-encoding-figure(
  e-unary-schema,
  caption: [一元操作与特殊函数格式 (E_UNARY, R)],
)

`E_UNARY` 位于 `q = 00`、`major4 = 0010`，使用 R 格式。`dom2` 取 `01`（Acc）或 `11`（Vec），`00` 与 `10` 保留；`[25]` 与 `rsv10[21:12]` 须置 0；`funct3 = 101..111` 保留。

#instruction-table(
  columns: (1.6fr, 0.45fr, 2.0fr, 2.15fr),
  caption: [一元操作与近似特殊函数指令],
)[
  | 指令                 | 格式  | 操作                         | 说明                             |
  | :------------------: | :---: | ---------------------------- | -------------------------------- |
  | `{a,v}abs`           | R     | `D[p] = abs(S[p])`           | 逐元素绝对值（清零符号位）。     |
  | `{a,v}neg`           | R     | `D[p] = -S[p]`               | 逐元素取负（翻转符号位）。       |
  | `{a,v}exp2.approx`   | R     | `D[p] = exp2_approx(S[p])`   | 逐元素近似计算 $2^x$。           |
  | `{a,v}rcp.approx`    | R     | `D[p] = rcp_approx(S[p])`    | 逐元素近似计算 $1 \/ x$。        |
  | `{a,v}rsqrt.approx`  | R     | `D[p] = rsqrt_approx(S[p])`  | 逐元素近似计算 $1 \/ sqrt(x)$。  |
]

近似特殊函数数学定义为 $"exp2_approx"(x) = 2^x$、$"rcp_approx"(x) = 1 \/ x$ 与 $"rsqrt_approx"(x) = 1 \/ sqrt(x)$。当数学结果为有限非零正规数时，相对误差不超过 $2^(-10)$；不要求正确舍入，亦不要求不同实现间逐位一致，但同一实现上相同输入须产生相同结果。

实现允许对近似特殊函数的非正规输入或结果执行保持符号置零（FTZ）；当数学结果为零或落入非正规数范围时，结果可为 $plus.minus 0$，上述相对误差界不适用。`exp2_approx` 结果上溢时返回 $+infinity$；各近似函数的特殊输入按表执行，表中 NaN 输出均采用标准安静 NaN（`0x7fc00000`）：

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

```asm
afmadd{.f32} aD, aA, aB, aC
vfmadd{.f32} vD, vA, vB, vC
```

#rivet-encoding-figure(e-fma-schema, caption: [融合乘加格式 (E_FMA, R)])

`E_FMA` 位于 `q = 00`、`major4 = 0011`，使用 R 格式。`dom2` 取 `01`（Acc）或 `11`（Vec），`00` 与 `10` 保留；`[25]` 须置 0；`funct3 = 000` 为 `fmadd`（`001..111` 保留）；`C5[21:17]` 指定加数 `C`。

#instruction-table(
  columns: (0.95fr, 0.45fr, 2.05fr, 2.65fr),
  caption: [融合乘加指令],
)[
  | 指令          | 格式  | 操作                            | 说明                                        |
  | :-----------: | :---: | ------------------------------- | ------------------------------------------- |
  | `{a,v}fmadd`  | R     | `D[p] = fma(A[p], B[p], C[p])`  | Acc 或 Vec 融合乘加，单次 `f32` RNE 舍入。  |
]

数学定义为单次融合舍入：

$ D_p = op("round_f32")(A_p B_p + C_p) $

#note[
  `fma(A, B, C)` 仅执行单次舍入，与先 `mul(A, B)` 再 `add(..., C)` 在数值上不等价，软件在需要严格逐位复现时须注意区分。
]

== 掩码填充（`E_MASK`） <elementwise-mask>

```asm
amask.tail  aD, aS, xBounds, fill
amask.tril  aD, aS, xDelta,  fill
amask.triu  aD, aS, xDelta,  fill
vmask.tail  vD, vS, xLen,    fill
```

#rivet-encoding-figure(e-mask-schema, caption: [掩码填充格式 (E_MASK, R)])

`E_MASK` 位于 `q = 00`、`major4 = 0100`，使用 R 格式。`dom2` 取 `01`（Acc）或 `11`（Vec），`00` 与 `10` 保留；`[25]` 须置 0；`funct3 = 000` 为尾部掩码（Acc 与 Vec），`001` 与 `010` 分别为下三角与上三角掩码（仅 Acc 合法，`dom2 != 01` 时触发 `ILLEGAL_INST`），`011..111` 保留；`xBound5[21:17]` 指定边界 Scalar 寄存器，`fill5[16:12]` 选择 `f32` 填充常量。

#instruction-table(
  columns: (1.05fr, 0.45fr, 2.35fr, 2.65fr),
  caption: [掩码指令],
)[
  | 指令          | 格式  | 操作                                                 | 说明                                              |
  | :-----------: | :---: | ---------------------------------------------------- | ------------------------------------------------- |
  | `amask.tail`  | R     | `D[i,j] = (i < nRows && j < nCols) ? S[i,j] : fill`  | 保留行列坐标分别小于 `nRows`、`nCols` 的源元素。  |
  | `amask.tril`  | R     | `D[i,j] = (j - i <= xDelta) ? S[i,j] : fill`         | 保留满足 $j - i <= x["xDelta"]$ 的源元素。        |
  | `amask.triu`  | R     | `D[i,j] = (j - i >= xDelta) ? S[i,j] : fill`         | 保留满足 $j - i >= x["xDelta"]$ 的源元素。        |
  | `vmask.tail`  | R     | `D[j] = (j < xLen) ? S[j] : fill`                    | 保留索引小于 `x[xLen]` 的源元素。                 |
]

边界操作数解释规则如下：
- `amask.tail`：`x[xBounds]` 低 32 位为无符号 32-bit 行数 `nRows`，高 32 位为无符号 32-bit 列数 `nCols`。
- `vmask.tail`：`x[xLen]` 按无符号 64-bit 整数（`u64`）解释。
- `amask.tril` 与 `amask.triu`：`x[xDelta]` 按有符号 64-bit 整数（`s64`）解释；边界相等时保留元素（例如 `xDelta = 0` 时 `tril` 保留主对角线及其下方元素，`triu` 保留主对角线及其上方元素）。

`fill5[16:12]` 编码与汇编常量记号如下：

#manual-table(
  columns: (1fr, 1.3fr, 1.3fr),
  inset: 3.5pt,
  caption: [fill5 填充常量编码],
)[
  | `fill5`         | `f32` 常量   | 汇编写法  |
  | --------------- | ------------ | --------- |
  | `00000`         | `+0.0`       | `+0.0`    |
  | `00001`         | `+1.0`       | `+1.0`    |
  | `00010`         | `-1.0`       | `-1.0`    |
  | `00011`         | `+2.0`       | `+2.0`    |
  | `00100`         | `-2.0`       | `-2.0`    |
  | `00101`         | `+0.5`       | `+0.5`    |
  | `00110`         | `-0.5`       | `-0.5`    |
  | `00111`         | $+infinity$  | `+inf`    |
  | `01000`         | $-infinity$  | `-inf`    |
  | `01001..11111`  | 保留         | —         |
]

#example[
  以下示例演示 Attention score 的因果掩码与 `Vec` 上的 Softmax 后处理：

  ```asm
  # 因果掩码：保留 j - i <= xDelta，其余填 -inf
  amask.tril     aScore, aScore, xDelta, -inf

  # Vec Softmax 后处理
  vsub           v0, vScore, vMax
  vmul           v1, v0, vLog2e
  vexp2.approx   v2, v1
  vrcp.approx    v3, vSum
  vmul           vOut, v2, v3
  ```
]

= 归约 <reduction>

本章定义归约指令族 `E_RED`（`q = 00`、`major4 = 0101`，R 格式），包含 `Acc` 按行归约与 `Vec` 向量归约。行归约为每行产生一个结果写入 `Vec`；向量归约将单值结果广播至目的 `Vec` 的全部有效 lane。

#instruction-table(
  columns: (1.45fr, 0.45fr, 2.2fr, 2.55fr),
  caption: [归约指令],
)[
  | 指令                   | 格式  | 操作                                                                | 说明                                       |
  | :--------------------: | :---: | ------------------------------------------------------------------- | ------------------------------------------ |
  | `areduce.rows.sum`     | R     | $"vD"[i] = sum_j "aS"[i,j]$                                         | 将 Acc 按行求和写入 Vec。                  |
  | `areduce.rows.max`     | R     | $"vD"[i] = max_j "aS"[i,j]$                                         | 将 Acc 按行取最大写入 Vec。                |
  | `areduce.rows.sumsq`   | R     | $"vD"[i] = sum_j "aS"[i,j]^2$                                       | 将 Acc 每行有效元素的平方和写入 Vec。      |
  | `areduce.rows.absmax`  | R     | $"vD"[i] = max_j abs("aS"[i,j])$                                    | 将 Acc 每行有效元素的绝对值最大写入 Vec。  |
  | `areduce.rows.argmax`  | R     | $"vIdx"[i] = "best_index"$ #linebreak() $"vVal"[i] = "best_value"$  | 将每行最大值的索引与值分别写入两个 Vec。   |
  | `vreduce.sum`          | R     | $"vD"[j] = sum_k "vS"[k]$                                           | 将 `f32` Vec 有效 lane 求和并广播。        |
  | `vreduce.max`          | R     | $"vD"[j] = max_k "vS"[k]$                                           | 将 `f32` Vec 有效 lane 取最大并广播。      |
  | `vreduce.sumsq`        | R     | $"vD"[j] = sum_k "vS"[k]^2$                                         | 将 `f32` Vec 有效 lane 平方和并广播。      |
  | `vreduce.argmax`       | R     | $"vIdx"[j] = "best_index"$ #linebreak() $"vVal"[j] = "best_value"$  | 将最大值的索引与值分别广播至两个 Vec。     |
]

== 矩阵按行归约 <reduce-areduce>

```asm
areduce.rows.sum    vD, aS
areduce.rows.max    vD, aS
areduce.rows.sumsq  vD, aS
areduce.rows.absmax vD, aS
```

#rivet-encoding-figure(e-red-schema, caption: [单目的归约格式 (E_RED, R)])

`E_RED` 位于 `q = 00`、`major4 = 0101`，使用 R 格式，编码规则为 @reduce-areduce、@reduce-vreduce 与 @reduce-argmax 共用：`sel3 = {dom2, 0}`（`[25]` 须置 0），`dom2 = 01` 选择 `Acc` 行归约、`11` 选择 `Vec` 向量归约，`00` 与 `10` 保留；`rsv5[21:17]` 须置 0；`funct3` 为 `000`（`sum`）、`001`（`max`）、`010`（`sumsq`）、`011`（`argmax`）或 `100`（`absmax`，仅 `dom2 = 01` 合法），`101..111` 保留。单目的归约（`funct3 != 011`）的 `vVal5[16:12]` 须置 0。

`areduce.rows.*` 要求 $op("max_idx")("vD") = op("max_row")("aS")$，否则触发 `CFG_USAGE_ERR`。对每一有效行 $0 <= i <= op("max_row")("aS")$，取 `aS[i, 0..max_col(aS)]` 按固定的相邻二叉树 `tree_reduce` 归约（每层从左到右合并相邻节点；节点数为奇数时，最右节点直接进入下一层）：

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

#manual-table(
  columns: (1.2fr, 3fr),
  inset: 3.5pt,
  caption: [行归约操作],
)[
  | 指令                   | 归约表达式                                        |
  | ---------------------- | ------------------------------------------------- |
  | `areduce.rows.sum`     | `tree_reduce(row, add_f32_rne)`                   |
  | `areduce.rows.max`     | `tree_reduce(row, pair_max)`                      |
  | `areduce.rows.sumsq`   | `tree_reduce([round_f32(x_j^2)]_j, add_f32_rne)`  |
  | `areduce.rows.absmax`  | `tree_reduce([absmax_leaf(x_j)]_j, pair_max)`     |
]

`pair_max` 取两数较大者；单侧为 NaN 返回另一侧，两侧均为 NaN 返回左侧；相等时 `+0` 与 `-0` 取 `+0`，其余相等值取左侧。`absmax_leaf(x)` 将 NaN 视为 `+0`，其余值取绝对值。

#note[
  `absmax` 仅定义行归约形式，把取绝对值与“NaN 视为 `+0`”融合进归约树，用于为 `aquant.rows.q8s32` 计算每行 scale。
]

== 向量归约 <reduce-vreduce>

```asm
vreduce.sum   vD, vS
vreduce.max   vD, vS
vreduce.sumsq vD, vS
```

`vreduce` 对 `vS[0..max_idx(vS)]` 执行 `tree_reduce`，再将标量结果写入 `vD` 的每个有效 lane（编码见 @reduce-areduce）：

#manual-table(
  columns: (1fr, 3fr),
  inset: 3.5pt,
  caption: [向量归约操作],
)[
  | 指令             | 归约表达式                                        |
  | ---------------- | ------------------------------------------------- |
  | `vreduce.sum`    | `tree_reduce(vS, add_f32_rne)`                    |
  | `vreduce.max`    | `tree_reduce(vS, pair_max)`                       |
  | `vreduce.sumsq`  | `tree_reduce([round_f32(vS[j]^2)], add_f32_rne)`  |
]

== 最大值与索引归约 <reduce-argmax>

```asm
areduce.rows.argmax vIdx, vVal, aS
vreduce.argmax      vIdx, vVal, vS
```

#rivet-encoding-figure(
  e-red-argmax-schema,
  caption: [argmax 归约格式 (E_RED, R)],
)

两条指令从 `f32` 源数据中找出最大值，将逻辑索引以 `u32` 写入 `vIdx`（`vIdx5[6:2]`），将数值以 `f32` 写入 `vVal`（`vVal5[16:12]`）。两个目的寄存器均为 `Vec`，且不得同号（`vIdx == vVal` 属于保留编码，触发 `ILLEGAL_INST`）。

`argmax_tree` 沿用 @reduce-areduce 的相邻二叉树，节点携带 `(index, value)`：两候选均为数值时取较大者，相等（含 `+0` 与 `-0`）时取较小索引；单侧为 NaN 取另一侧，两侧均为 NaN 保留左侧（全 NaN 时返回索引 0 与首个元素的 NaN 位模式）。

`areduce.rows.argmax` 要求 `max_idx(vIdx) == max_row(aS)` 且 `max_idx(vVal) == max_row(aS)`，否则触发 `CFG_USAGE_ERR`：

```text
for 0 <= i <= max_row(aS):
    (best_index, best_value) ← argmax_tree((j, aS[i,j]) for 0 <= j <= max_col(aS))
    vIdx[i] ← best_index
    vVal[i] ← best_value
```

`vreduce.argmax` 将结果分别广播到 `vIdx` 和 `vVal` 的全部有效 lane：

```text
(best_index, best_value) ← argmax_tree((j, vS[j]) for 0 <= j <= max_idx(vS))
for 0 <= j <= max_idx(vIdx):
    vIdx[j] ← best_index
for 0 <= j <= max_idx(vVal):
    vVal[j] ← best_value
```

== 归约的 NaN 规则

#manual-table(
  caption: [归约的 NaN 规则],
)[
  | 归约                   | 有数值和 NaN                  | 全部为 NaN          | 说明                              |
  | ---------------------- | ----------------------------- | ------------------- | --------------------------------- |
  | `sum` / `sumsq`        | 结果为 NaN                    | 结果为 NaN          | NaN 沿加法树传播                  |
  | `max`                  | 忽略 NaN，得到数值结果        | 结果为 NaN          | 单侧为 NaN 时返回另一侧           |
  | `absmax`               | NaN 视为 `+0`                 | 结果为 `+0`         | 用于量化 scale                    |
  | `areduce.rows.argmax`  | 忽略 NaN，取最大数值及其索引  | 索引为 0，值为 NaN  | 数值并列时取较小索引              |
  | `vreduce.argmax`       | 忽略 NaN，取最大数值及其索引  | 索引为 0，值为 NaN  | 索引与值分别广播；并列取较小索引  |
]

#example[
  以下示例演示 RMSNorm 行归约（设每行有 $N$ 个有效元素，`xInvN` 和 `xEps` 低 32 位分别保存 $1 / N$ 和 $epsilon$ 的 `f32` 位模式）：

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

本章汇总全部 96 条 NPU 指令的格式、完整 32 位编码与定义章节。标量指令见 RV64IM 规范。

编码列按 bit 31 至 bit 0 排列，`0`/`1` 表示固定位或保留零位，`?` 下方标注对应操作数字段；逐元素与向量广播助记符省略 `.f32`。四种指令格式的通用位段模板如下：

#manual-table(
  columns: (0.45fr, 3.8fr),
  inset: 3.5pt,
  stroke: 0.35pt + luma(195),
  caption: [指令格式编码模板],
)[
  | 格式  | 编码模板                                                                                                                                                      |
  | :---: | :------------------------------------------------------------------------------------------------------------------------------------------------------------ |
  | R     | #format-bits(("????", "major4"), ("???", "sel3"), ("???", "funct3"), ("?????", "aux5"), ("?????", "src2"), ("?????", "src1"), ("?????", "dst"), ("??", "q"))  |
  | M     | #format-bits(("0000", "major4"), ("???", "sel3"), ("???", "funct3"), ("??????????", "uimm10"), ("?????", "xBase"), ("?????", "D/S"), ("01", "q"))             |
  | I     | #format-bits(("????", "major4"), ("??", "sel2"), ("???", "funct3"), ("????????????????", "imm16"), ("?????", "D/slot"), ("??", "q"))                          |
  | Z     | #format-bits(("0111", "major4"), ("000", "rsv3"), ("???", "funct3"), ("00000 00000 00000 00000", "rsv20"), ("10", "q"))                                       |
]

== 标量、同步与配置

#instruction-index(caption: [同步与配置指令清单])[
  | 指令          | 格式  | 编码                                                                                   | 章节          |
  | :-----------: | :---: | :------------------------------------------------------------------------------------- | :------------ |
  | `fence.mem`   | Z     | `0111 000 000 00000 00000 00000 00000 10`                                              | @scalar-sync  |
  | `fence.all`   | Z     | `0111 000 001 00000 00000 00000 00000 10`                                              | @scalar-sync  |
  | `kernel.end`  | Z     | `0111 000 010 00000 00000 00000 00000 10`                                              | @scalar-sync  |
  | `mc.seti`     | I     | #operand-bits("0100 00 000 000????? 000????? ????? 10", "max_col", "max_row", "mcK")   | @cfg-seti     |
  | `vc.seti`     | I     | #operand-bits("0100 01 000 00000000000 ????? ????? 10", "max_idx", "vcK")              | @cfg-seti     |
  | `md.seti`     | I     | #operand-bits("0100 10 000 ???????????????? ????? 10", "stride", "mdK")                | @cfg-seti     |
  | `mc.setx`     | R     | #operand-bits("0101 000 000 00000 ????? ????? ????? 10", "xMaxCol", "xMaxRow", "mcK")  | @cfg-reg      |
  | `vc.setx`     | R     | #operand-bits("0101 010 000 00000 00000 ????? ????? 10", "xMaxIdx", "vcK")             | @cfg-reg      |
  | `md.setx`     | R     | #operand-bits("0101 100 000 00000 00000 ????? ????? 10", "xStride", "mdK")             | @cfg-reg      |
  | `bind.cfg`    | R     | #operand-bits("0110 ??0 000 00000 ????? ????? ????? 10", "dom2", "N", "K", "D")        | @cfg-bind     |
  | `bind.mem`    | R     | #operand-bits("0110 ??1 000 00000 ????? ????? ????? 10", "dom2", "N", "K", "D")        | @cfg-bind     |
]

== 地址与访存

#instruction-index(caption: [地址与访存指令清单])[
  | 指令            | 格式  | 编码                                                                              | 章节         |
  | :-------------: | :---: | :-------------------------------------------------------------------------------- | :----------- |
  | `tload`         | M     | #operand-bits("0000 000 000 ?????????? ????? ????? 01", "uimm10", "xBase", "tD")  | @mem-block   |
  | `tstore`        | M     | #operand-bits("0000 000 001 ?????????? ????? ????? 01", "uimm10", "xBase", "tS")  | @mem-block   |
  | `tload.t`       | M     | #operand-bits("0000 000 100 ?????????? ????? ????? 01", "uimm10", "xBase", "tD")  | @transpose   |
  | `tstore.t`      | M     | #operand-bits("0000 000 101 ?????????? ????? ????? 01", "uimm10", "xBase", "tS")  | @transpose   |
  | `aload`         | M     | #operand-bits("0000 010 000 ?????????? ????? ????? 01", "uimm10", "xBase", "aD")  | @mem-block   |
  | `astore`        | M     | #operand-bits("0000 010 001 ?????????? ????? ????? 01", "uimm10", "xBase", "aS")  | @mem-block   |
  | `vload`         | M     | #operand-bits("0000 110 000 ?????????? ????? ????? 01", "uimm10", "xBase", "vD")  | @mem-block   |
  | `vstore`        | M     | #operand-bits("0000 110 001 ?????????? ????? ????? 01", "uimm10", "xBase", "vS")  | @mem-block   |
  | `tload.gather`  | R     | #operand-bits("0000 000 010 00000 ????? ????? ????? 01", "vIdx", "xBase", "tD")   | @mem-gather  |
  | `vload.gather`  | R     | #operand-bits("0000 110 010 00000 ????? ????? ????? 01", "vIdx", "xBase", "vD")   | @mem-gather  |
]

== 填充与搬运

#instruction-index(caption: [填充与搬运指令清单])[
  | 指令            | 格式  | 编码（31..0）                                                                       | 章节           |
  | :-------------: | :---: | :---------------------------------------------------------------------------------- | :------------- |
  | `afill`         | I     | #operand-bits("0001 01 000 ???????????????? ????? 01", "imm16", "aD")               | @fill-instr    |
  | `vfill`         | I     | #operand-bits("0001 11 000 ???????????????? ????? 01", "imm16", "vD")               | @fill-instr    |
  | `afillx`        | R     | #operand-bits("0010 010 000 00000 00000 ????? ????? 01", "xS", "aD")                | @fill-instr    |
  | `vfillx`        | R     | #operand-bits("0010 110 000 00000 00000 ????? ????? 01", "xS", "vD")                | @fill-instr    |
  | `acopy`         | R     | #operand-bits("0010 010 001 00000 00000 ????? ????? 01", "aS", "aD")                | @copy-instr    |
  | `vcopy`         | R     | #operand-bits("0010 110 001 00000 00000 ????? ????? 01", "vS", "vD")                | @copy-instr    |
  | `ainsert.row`   | R     | #operand-bits("0011 00? 000 00000 ????? ????? ????? 01", "IS", "rd", "vS", "aD")    | @row-move-acc  |
  | `aextract.row`  | R     | #operand-bits("0011 00? 001 00000 ????? ????? ????? 01", "IS", "rs", "aS", "vD")    | @row-move-acc  |
  | `vinsert`       | R     | #operand-bits("0011 00? 010 00000 ????? ????? ????? 01", "IS", "lane", "xS", "vD")  | @lane-move     |
  | `vbroadcast`    | R     | #operand-bits("0011 00? 011 00000 ????? ????? ????? 01", "IS", "lane", "vS", "vD")  | @lane-move     |
]

== 矩阵乘、导出与量化

#instruction-index(caption: [矩阵乘、导出与量化指令清单])[
  | 指令                 | 格式  | 编码                                                                                  | 章节             |
  | :------------------: | :---: | :------------------------------------------------------------------------------------ | :--------------- |
  | `mma.nt.zero`        | R     | #operand-bits("0000 000 000 00000 ????? ????? ????? 10", "tB", "tA", "cD")            | @matrix-mma      |
  | `mma.nt.acc`         | R     | #operand-bits("0000 000 001 00000 ????? ????? ????? 10", "tB", "tA", "cD")            | @matrix-mma      |
  | `vmma.nt.zero`       | R     | #operand-bits("0000 000 010 ????? ????? ????? ????? 10", "row", "tB", "tA", "cD")     | @matrix-vmma-nt  |
  | `vmma.nt.acc`        | R     | #operand-bits("0000 000 011 ????? ????? ????? ????? 10", "row", "tB", "tA", "cD")     | @matrix-vmma-nt  |
  | `adrain`             | R     | #operand-bits("0001 000 000 000?? ????? ????? ????? 10", "cS", "vCol", "vRow", "aD")  | @matrix-drain    |
  | `adrain.add`         | R     | #operand-bits("0001 000 001 000?? ????? ????? ????? 10", "cS", "vCol", "vRow", "aD")  | @matrix-drain    |
  | `adrain.f32`         | R     | #operand-bits("0001 000 010 000?? 00000 00000 ????? 10", "cS", "aD")                  | @matrix-drain    |
  | `vdrain`             | R     | #operand-bits("0001 100 000 000?? ????? ????? ????? 10", "cS", "vCol", "xRow", "vD")  | @matrix-drain    |
  | `vdrain.add`         | R     | #operand-bits("0001 100 001 000?? ????? ????? ????? 10", "cS", "vCol", "xRow", "vD")  | @matrix-drain    |
  | `vdrain.f32`         | R     | #operand-bits("0001 100 010 000?? 00000 00000 ????? 10", "cS", "vD")                  | @matrix-drain    |
  | `aquant.rows.q8s32`  | R     | #operand-bits("0010 000 000 00000 ????? ????? ????? 10", "vScale", "aS", "tD")        | @quantization    |
  | `tdequant.rows.f32`  | R     | #operand-bits("0010 000 001 00000 ????? ????? ????? 10", "vScale", "tS", "aD")        | @quantization    |
]

== 逐元素运算、广播与掩码

#instruction-index(caption: [Acc 二元逐元素指令清单])[
  | 指令     | 格式  | 编码                                                                        | 章节              |
  | :------: | :---: | :-------------------------------------------------------------------------- | :---------------- |
  | `aadd`   | R     | #operand-bits("0000 010 000 00000 ????? ????? ????? 00", "aB", "aA", "aD")  | @elementwise-ops  |
  | `aaddx`  | R     | #operand-bits("0000 011 000 00000 ????? ????? ????? 00", "xS", "aA", "aD")  | @elementwise-ops  |
  | `asub`   | R     | #operand-bits("0000 010 001 00000 ????? ????? ????? 00", "aB", "aA", "aD")  | @elementwise-ops  |
  | `asubx`  | R     | #operand-bits("0000 011 001 00000 ????? ????? ????? 00", "xS", "aA", "aD")  | @elementwise-ops  |
  | `amul`   | R     | #operand-bits("0000 010 010 00000 ????? ????? ????? 00", "aB", "aA", "aD")  | @elementwise-ops  |
  | `amulx`  | R     | #operand-bits("0000 011 010 00000 ????? ????? ????? 00", "xS", "aA", "aD")  | @elementwise-ops  |
  | `amin`   | R     | #operand-bits("0000 010 011 00000 ????? ????? ????? 00", "aB", "aA", "aD")  | @elementwise-ops  |
  | `aminx`  | R     | #operand-bits("0000 011 011 00000 ????? ????? ????? 00", "xS", "aA", "aD")  | @elementwise-ops  |
  | `amax`   | R     | #operand-bits("0000 010 100 00000 ????? ????? ????? 00", "aB", "aA", "aD")  | @elementwise-ops  |
  | `amaxx`  | R     | #operand-bits("0000 011 100 00000 ????? ????? ????? 00", "xS", "aA", "aD")  | @elementwise-ops  |
]

#instruction-index(caption: [Vec 二元逐元素指令清单])[
  | 指令     | 格式  | 编码                                                                        | 章节              |
  | :------: | :---: | :-------------------------------------------------------------------------- | :---------------- |
  | `vadd`   | R     | #operand-bits("0000 110 000 00000 ????? ????? ????? 00", "vB", "vA", "vD")  | @elementwise-ops  |
  | `vaddx`  | R     | #operand-bits("0000 111 000 00000 ????? ????? ????? 00", "xS", "vA", "vD")  | @elementwise-ops  |
  | `vsub`   | R     | #operand-bits("0000 110 001 00000 ????? ????? ????? 00", "vB", "vA", "vD")  | @elementwise-ops  |
  | `vsubx`  | R     | #operand-bits("0000 111 001 00000 ????? ????? ????? 00", "xS", "vA", "vD")  | @elementwise-ops  |
  | `vmul`   | R     | #operand-bits("0000 110 010 00000 ????? ????? ????? 00", "vB", "vA", "vD")  | @elementwise-ops  |
  | `vmulx`  | R     | #operand-bits("0000 111 010 00000 ????? ????? ????? 00", "xS", "vA", "vD")  | @elementwise-ops  |
  | `vmin`   | R     | #operand-bits("0000 110 011 00000 ????? ????? ????? 00", "vB", "vA", "vD")  | @elementwise-ops  |
  | `vminx`  | R     | #operand-bits("0000 111 011 00000 ????? ????? ????? 00", "xS", "vA", "vD")  | @elementwise-ops  |
  | `vmax`   | R     | #operand-bits("0000 110 100 00000 ????? ????? ????? 00", "vB", "vA", "vD")  | @elementwise-ops  |
  | `vmaxx`  | R     | #operand-bits("0000 111 100 00000 ????? ????? ????? 00", "xS", "vA", "vD")  | @elementwise-ops  |
]

#instruction-index(caption: [向量广播指令清单])[
  | 指令           | 格式  | 编码                                                                        | 章节                |
  | :------------: | :---: | :-------------------------------------------------------------------------- | :------------------ |
  | `aaddv.byrow`  | R     | #operand-bits("0001 000 000 00000 ????? ????? ????? 00", "vS", "aA", "aD")  | @elementwise-bcast  |
  | `asubv.byrow`  | R     | #operand-bits("0001 000 001 00000 ????? ????? ????? 00", "vS", "aA", "aD")  | @elementwise-bcast  |
  | `amulv.byrow`  | R     | #operand-bits("0001 000 010 00000 ????? ????? ????? 00", "vS", "aA", "aD")  | @elementwise-bcast  |
  | `aaddv.bycol`  | R     | #operand-bits("0001 001 000 00000 ????? ????? ????? 00", "vS", "aA", "aD")  | @elementwise-bcast  |
  | `asubv.bycol`  | R     | #operand-bits("0001 001 001 00000 ????? ????? ????? 00", "vS", "aA", "aD")  | @elementwise-bcast  |
  | `amulv.bycol`  | R     | #operand-bits("0001 001 010 00000 ????? ????? ????? 00", "vS", "aA", "aD")  | @elementwise-bcast  |
]

#instruction-index(caption: [一元与近似特殊函数指令清单])[
  | 指令             | 格式  | 编码                                                                  | 章节                 |
  | :--------------: | :---: | :-------------------------------------------------------------------- | :------------------- |
  | `aabs`           | R     | #operand-bits("0010 010 000 00000 00000 ????? ????? 00", "aS", "aD")  | @elementwise-approx  |
  | `aneg`           | R     | #operand-bits("0010 010 001 00000 00000 ????? ????? 00", "aS", "aD")  | @elementwise-approx  |
  | `aexp2.approx`   | R     | #operand-bits("0010 010 010 00000 00000 ????? ????? 00", "aS", "aD")  | @elementwise-approx  |
  | `arcp.approx`    | R     | #operand-bits("0010 010 011 00000 00000 ????? ????? 00", "aS", "aD")  | @elementwise-approx  |
  | `arsqrt.approx`  | R     | #operand-bits("0010 010 100 00000 00000 ????? ????? 00", "aS", "aD")  | @elementwise-approx  |
  | `vabs`           | R     | #operand-bits("0010 110 000 00000 00000 ????? ????? 00", "vS", "vD")  | @elementwise-approx  |
  | `vneg`           | R     | #operand-bits("0010 110 001 00000 00000 ????? ????? 00", "vS", "vD")  | @elementwise-approx  |
  | `vexp2.approx`   | R     | #operand-bits("0010 110 010 00000 00000 ????? ????? 00", "vS", "vD")  | @elementwise-approx  |
  | `vrcp.approx`    | R     | #operand-bits("0010 110 011 00000 00000 ????? ????? 00", "vS", "vD")  | @elementwise-approx  |
  | `vrsqrt.approx`  | R     | #operand-bits("0010 110 100 00000 00000 ????? ????? 00", "vS", "vD")  | @elementwise-approx  |
]

#instruction-index(caption: [融合乘加与掩码指令清单])[
  | 指令                   | 格式  | 编码                                                                            | 章节               |
  | :-----------: | :---: | :--------------------------------------------------------------------------------------- | :----------------- |
  | `afmadd`      | R     | #operand-bits("0011 010 000 ????? ????? ????? ????? 00", "aC", "aB", "aA", "aD")         | @elementwise-fma   |
  | `vfmadd`      | R     | #operand-bits("0011 110 000 ????? ????? ????? ????? 00", "vC", "vB", "vA", "vD")         | @elementwise-fma   |
  | `amask.tail`  | R     | #operand-bits("0100 010 000 ????? ????? ????? ????? 00", "xBounds", "fill", "aS", "aD")  | @elementwise-mask  |
  | `amask.tril`  | R     | #operand-bits("0100 010 001 ????? ????? ????? ????? 00", "xDelta", "fill", "aS", "aD")   | @elementwise-mask  |
  | `amask.triu`  | R     | #operand-bits("0100 010 010 ????? ????? ????? ????? 00", "xDelta", "fill", "aS", "aD")   | @elementwise-mask  |
  | `vmask.tail`  | R     | #operand-bits("0100 110 000 ????? ????? ????? ????? 00", "xLen", "fill", "vS", "vD")     | @elementwise-mask  |
]

== 归约

#instruction-index(caption: [归约指令清单])[
  | 指令                   | 格式  | 编码                                                                            | 章节             |
  | :--------------------: | :---: | :------------------------------------------------------------------------------ | :--------------- |
  | `areduce.rows.sum`     | R     | #operand-bits("0101 010 000 00000 00000 ????? ????? 00", "aS", "vD")            | @reduce-areduce  |
  | `areduce.rows.max`     | R     | #operand-bits("0101 010 001 00000 00000 ????? ????? 00", "aS", "vD")            | @reduce-areduce  |
  | `areduce.rows.sumsq`   | R     | #operand-bits("0101 010 010 00000 00000 ????? ????? 00", "aS", "vD")            | @reduce-areduce  |
  | `areduce.rows.argmax`  | R     | #operand-bits("0101 010 011 00000 ????? ????? ????? 00", "vVal", "aS", "vIdx")  | @reduce-argmax   |
  | `areduce.rows.absmax`  | R     | #operand-bits("0101 010 100 00000 00000 ????? ????? 00", "aS", "vD")            | @reduce-areduce  |
  | `vreduce.sum`          | R     | #operand-bits("0101 110 000 00000 00000 ????? ????? 00", "vS", "vD")            | @reduce-vreduce  |
  | `vreduce.max`          | R     | #operand-bits("0101 110 001 00000 00000 ????? ????? 00", "vS", "vD")            | @reduce-vreduce  |
  | `vreduce.sumsq`        | R     | #operand-bits("0101 110 010 00000 00000 ????? ????? 00", "vS", "vD")            | @reduce-vreduce  |
  | `vreduce.argmax`       | R     | #operand-bits("0101 110 011 00000 ????? ????? ????? 00", "vVal", "vS", "vIdx")  | @reduce-argmax   |
]
