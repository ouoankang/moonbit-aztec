# 一致性证据与口径

本文记录 moonbit-aztec 0.1.0 实际验证了什么、没验证什么，以及如何复现。数字与
`docs/zxing_report.json` 均为 2026-12-18 在本仓库上的运行结果。

## 1. 口径

- **标准**：ISO/IEC 24778（Aztec Code）。仓库不内含标准原文；实现依据格式的公开
  描述与 ZXing / zxing-cpp 的算法参考（见 NOTICE）。
- **外部基准**：zxing-cpp 3.2.2（pip `zxing-cpp`，随附的 Python 绑定）。
- **不存在官方的「Aztec 一致性测试套件」**，因此本仓库的一致性证据分四层：
  独立实现校验（RS）、单元测试与黄金向量、双向跨实现对拍、以及显式的「未覆盖」清单。

## 2. 独立实现校验：Reed-Solomon

`src/aztec/rs_wbtest.mbt` 把编码后的校验字节钉在独立 Python 实现
（`scripts/rs_reference.py`）的输出上，覆盖全部五个域：

```text
w=4  ec=5  -> [1, 2, 3, 13, 11, 15, 12, 11]
w=6  ec=5  -> [1, 2, 3, 54, 31, 27, 22, 42]
w=8  ec=5  -> [1, 2, 3, 53, 46, 95, 0, 75]
w=10 ec=5  -> [1, 2, 3, 781, 14, 843, 606, 302]
w=12 ec=5  -> [1, 2, 3, 3079, 3895, 3865, 2432, 1517]
w=8  ec=10 -> [31, 0, 255, 17, 200, 109, 49, 149, 137, 235, 203, 18, 64, 148, 94]
```

解码正确性用确定性 LCG 注入错误验证：每个域在 `0..floor(ec/2)` 档位、每档 6 个种子
下精确还原并报告正确纠错数；超出唯一译码半径的破坏必须抛出 `UncorrectableError`。

## 3. 单元测试（`moon test --target wasm`：21/21）

| 文件 | 关注点 |
| --- | --- |
| `rs_wbtest.mbt` | RS 校验向量、纠错半径内恢复、超界拒绝 |
| `encode_test.mbt` | 黄金矩阵/指纹、选层阶梯、强制层数、参数与容量拒绝、全模式往返、二进制 0x00–0xFF、ECI、GS1、ECC 比例、静区渲染 |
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
| C. 默认选项文本/GS1 语料中矩阵逐模块一致 | 7 / 18 |
| 同符号尺寸 | 15 / 18 |

语料（28 条）：11 条 ASCII（含单字符、URL、JSON、标点、CRLF、含控制/成对 PUNCT 的
文本）、3 条 UTF-8（中文、emoji、混合）、3 条原始字节（含全 0x00–0xFF）、1 条 GS1
`(01)01234567890128`、6 条选项（`--ecc 0/10/50`、`--layers -2/4/23`）、7 条随机 ASCII
（6–520 字节）。

补充事实：

- GS1：我方 `--gs1` 编码 `0101234567890128` 与 zxing-cpp `create_barcode("(01)01234567890128", gs1=True)`
  的矩阵逐模块一致；zxing-cpp 读回时报告 `ContentType.GS1` 与文本 `(01)01234567890128`。
- 非 ASCII 文本：`encode_text("你好，世界")` 的矩阵与 zxing-cpp 一致（带 ECI 26）。
- 二进制载荷：zxing-cpp 写原始字节时会自行加 ECI 899；我方不加 ECI 直接编码原始
  0–255 字节流。互相对方可解，但这不是逐位一致的场景（见下节）。

## 5. 不一致、未覆盖与已知边界

**矩阵并非总是逐位一致。** 18 条默认选项的文本/GS1 语料里 7 条逐模块一致、15 条尺寸
一致，其余 3 条符号尺寸不同；JSON/URL 等部分案例我方高层 DP 找到与 zxing-cpp 不同、
有时更短的模式序列（例如 URL 例：我方 compact-2 24 码字，zxing-cpp 25 码字）。二者
都产生合法且可被对方解码的符号，但逐位一致不能作为普遍承诺。

**已知未实现 / 未验证：**

- 图像层：符号定位、旋转角估计、透视 / 光照校正、阈值二值化均不在本库内；对拍脚本
  只把**无噪声、轴对齐的渲染图**交给 zxing-cpp（`is_pure=True`），不代表能处理实拍图。
- Aztec Rune（11×11 单字节符号，mode message 做了 XOR 掩码）不支持解码或编码。
- FNC2–FNC6、结构化追加（structured append）未实现。
- ECI：解码器接受任意合法 ECI 设计符，但只对 ECI 3/1（ISO-8859-1）、26（UTF-8）、
  27/170（ASCII）做文本转换；其他 ECI 的 `text()` 按逐字节 Latin-1 退化，`bytes()` 与
  `eci_values()` 保持精确。编码器不做字符集转码。
- 纠错能力只在单元测试里以确定性的单比特/符号翻转抽查（如 15×15 的角点翻转）；
  未做大规模随机噪声 / 擦除信道统计。
- 极端容量只在 `A`×1600（full 23 层，12 位码字）上验证；未覆盖 32 层上限的
  满容量符号。四方向旋转仅限整 90°，不处理镜像或任意角度。

## 6. 复现

```bash
moon check --deny-warn
moon check --target all
moon test --target wasm
python scripts/rs_reference.py
python -m pip install zxing-cpp numpy
python scripts/verify_zxing.py --report docs/zxing_report.json
```

CI（`.github/workflows/ci.yml`）在 Ubuntu + Node 上执行同一组命令（`verify_zxing.py`
通过 `moon build --target js` 产物调用 CLI）。
