# 一致性证据与口径

本文记录 moonbit-aztec 0.1.0 实际验证了什么、没验证什么，以及如何复现。数字与
`docs/zxing_report.json` 均为 2026-12-18 在本仓库上的运行结果。

## 1. 口径

- **标准**：ISO/IEC 24778（Aztec Code）。仓库不内含标准原文；实现依据格式的公开
  描述与 ZXing / zxing-cpp 的算法参考（见 NOTICE）。
- **外部基准**：zxing-cpp 3.2.2（pip `zxing-cpp`，随附的 Python 绑定）。
- **不存在官方的「Aztec 一致性测试套件」**，因此本仓库的一致性证据分四层：
  同仓库第二实现的 RS 校验、单元测试与黄金向量、与外部实现 zxing-cpp 的双向
  对拍，以及显式的「未覆盖」清单。

## 2. 第二实现校验：Reed-Solomon

`scripts/rs_reference.py` 是用 Python 另写的一条独立代码路径（同一作者、同一
仓库，不共享 MoonBit 代码），作用只是防止实现与自己的测试互相拟合；它**不是**
第三方独立实现，因此不作为外部权威证据。RS 的外部证据在第 4 节：zxing-cpp 能
读回我方符号，且黄金矩阵与 zxing-cpp 逐模块一致。

`src/aztec/rs_wbtest.mbt` 把编码后的校验字节钉在该脚本的输出上，覆盖全部五个域
（CI 运行 `python scripts/rs_reference.py --check`，逐条核对下列向量仍原样出现在
测试文件里）：

```text
w=4  ec=5  -> [1, 2, 3, 13, 11, 15, 12, 11]
w=6  ec=5  -> [1, 2, 3, 54, 31, 27, 22, 42]
w=8  ec=5  -> [1, 2, 3, 53, 46, 95, 0, 75]
w=10 ec=5  -> [1, 2, 3, 781, 14, 843, 606, 302]
w=12 ec=5  -> [1, 2, 3, 3079, 3895, 3865, 2432, 1517]
w=8  ec=10 -> [31, 0, 255, 17, 200, 109, 49, 149, 137, 235, 203, 18, 64, 148, 94]
```

解码正确性用确定性 LCG 注入错误验证：每个域固定一个纠错字数（`w=4/6/8/10/12`
对应 `ec=5/7/10/16/24`），在 `0..floor(ec/2)` 每一档、每档 6 个种子下精确还原并
报告正确纠错数；另有一个 `w=6, ec=5` 的 6 错误样本，超出唯一译码半径，必须抛出
`UncorrectableError`。

## 3. 单元测试（`moon test --target wasm` 与 `--target js`：均为 22/22）

| 文件 | 关注点 |
| --- | --- |
| `rs_wbtest.mbt` | RS 校验向量、纠错半径内恢复、超界拒绝 |
| `encode_test.mbt` | 黄金矩阵/指纹、选层阶梯、强制层数、参数与容量拒绝、全模式往返、二进制 0x00–0xFF、ECI、GS1、ECC 比例、静区渲染、SVG 输出（属性引号与静区偏移） |
| `decode_test.mbt` | zxing-cpp 黄金矩阵、四方向旋转、翻模块后的纠错计数、非法矩阵/模式环破坏拒绝、矩阵 ASCII 往返与越界 |

其中四个黄金符号：

| 载荷 | 符号 | 元数据 | 锚点 |
| --- | --- | --- | --- |
| `HELLO-123` | 15×15 | compact, 1 层, 9 码字 | 与 zxing-cpp 逐模块一致（内嵌全文） |
| `Hello World! 123 #?` | 19×19 | compact, 2 层, 20 码字 | 与 zxing-cpp 逐模块一致（内嵌全文） |
| `A`×300 | 53×53 | full, 9 层, 150 码字, 10 位码字 | 指纹 47740，与 zxing-cpp 一致 |
| `A`×1600 | 113×113 | full, 23 层, 667 码字, 12 位码字 | 指纹 52816，与 zxing-cpp 一致 |

（指纹 = 对矩阵逐行把 `#`/`.` 视为 1/0 的 `h = (h*131 + bit) mod 65521`。）

## 4. 双向跨实现对拍（`scripts/verify_zxing.py`）

| 检查 | 结果 |
| --- | --- |
| A. 我方编码 → 渲染为图像（静区 3、4 像素/模块）→ zxing-cpp `read_barcodes(is_pure=True)`，字节一致 | **28 / 28** |
| B. zxing-cpp `create_barcode(..., Aztec)` → 从其 SVG 解析矩阵 → 我方解码，字节一致 | **28 / 28** |
| 文本载荷的 `text()` 与原文完全一致（含 CRLF、UTF-8、emoji） | **24 / 24** |
| C. 默认选项的 18 条文本语料中矩阵逐模块一致 | 7 / 18 |
| 其中符号尺寸一致 | 15 / 18 |

语料（28 条）：8 条 ASCII 文本（单字符、短句、URL、JSON、全部可打印标点、CRLF、
数字与成对 PUNCT）；3 条 UTF-8（中文、emoji、混合，均自动带 ECI 26）；3 条原始
字节（含全部 0x00–0xFF）；1 条 GS1 `(01)01234567890128`；6 条选项（`--ecc
0/10/50`、`--layers -2/4/23`）；7 条随机 ASCII（6–520 字节）。

补充事实（均为本次运行实测）：

- GS1：我方 `--gs1` 编码 `0101234567890128` 与 zxing-cpp `create_barcode("(01)01234567890128", gs1=True)`
  的矩阵逐模块一致（19×19，compact-2，14 个数据码字）；zxing-cpp 读回我方符号时报告
  `ContentType.GS1`、符号标识 `]z1`、文本 `(01)01234567890128` 与载荷字节 `0101234567890128`。
  GS1 用例带 `--gs1` 选项，因此不计入「默认参数」的 C 组 18 条。
- 非 ASCII 文本：`encode_text("你好，世界")` 的矩阵与 zxing-cpp 逐模块一致（带 ECI 26，
  19×19，compact-2，26 个数据码字），属于 C 组 7 条逐模块一致之一。
- 二进制载荷：zxing-cpp 写原始字节时会自行加 ECI 899；我方不加 ECI 直接编码原始
  0–255 字节流。互相对方可解，但这不是逐位一致的场景（见下节）。
- 大符号：2200 字节的确定性载荷（`0x00..0xFF` 循环 8 次再加前 152 字节）以
  `--ecc 0 --layers 32` 编码得到 151×151、full 32 层、1298 个数据码字；zxing-cpp
  读回的字节完全一致，本库 `decode` 也还原一致。另有 256 个单字节载荷与 200 条
  控制/标点/高位字节混合串做过双向抽查，均无失败（一次性脚本，不在 CI 语料内）。

## 5. 不一致、未覆盖与已知边界

**矩阵并非总是逐位一致。** 18 条默认选项的文本语料里 7 条逐模块一致、15 条尺寸
一致，其余 3 条符号尺寸不同。逐模块一致的 7 条是 `ascii/single`、`ascii/hello`、
`ascii/hello-world`、`ascii/crlf`、`ascii/digit-pairs`、`unicode/cjk`、`random/ascii-6`；
尺寸不同的 3 条是 `random/ascii-55`（我方 27×27，zxing-cpp 31×31）、`random/ascii-120`
（41×41 vs 45×45）、`random/ascii-260`（57×57 vs 61×61）。即使是同尺寸的用例，模式
序列也可以不同：例如 URL 例两边都是 compact-3（23×23），我方 30 个数据码字，
zxing-cpp 31 个。二者都产生合法且可被对方解码的符号，但逐位一致不能作为普遍承诺。

**已知未实现 / 未验证：**

- 图像层：符号定位、旋转角估计、透视 / 光照校正、阈值二值化均不在本库内；对拍脚本
  只把**无噪声、轴对齐的渲染图**交给 zxing-cpp（`is_pure=True`），不代表能处理实拍图。
- Aztec Rune（11×11 单字节符号，mode message 做了 XOR 掩码）不支持解码或编码。
- FNC2–FNC6、结构化追加（structured append）未实现。
- ECI：解码器接受任意合法 ECI 设计符（`FLG(n)` 的 1–6 位十进制），但只有默认
  （无 ECI）、ECI 1/3（ISO-8859-1）与 ECI 26（UTF-8，lossy）有对应文本转换；
  其余 ECI（包括 27/170）的 `text()` 统一回退为逐字节 Latin-1，不按声明字符集
  转码，`bytes()` 与 `eci_values()` 保持精确。编码器不做字符集转码。
- 纠错能力只在单元测试里以确定性的单比特/符号翻转抽查（如 15×15 的角点翻转）；
  未做大规模随机噪声 / 擦除信道统计。
- 极端容量：正式语料覆盖到 `A`×1600（full 23 层）；另有上文 2200 字节 full 32 层
  的对拍实测（151×151），但 32 层容量上界未做穷尽搜索。四方向旋转仅限整 90°，
  不处理镜像或任意角度。

## 6. 复现

```bash
moon check --deny-warn
moon check --target all
moon test --target wasm
moon test --target js
python scripts/rs_reference.py --check
python -m pip install zxing-cpp==3.2.2 numpy
python scripts/verify_zxing.py --report docs/zxing_report.json
```

CI（`.github/workflows/ci.yml`）在 Ubuntu + Node 上执行同一组命令（`verify_zxing.py`
通过 `moon build --target js` 产物调用 CLI）。
