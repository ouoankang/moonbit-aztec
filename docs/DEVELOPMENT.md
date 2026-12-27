# 开发与验证

目标标准：ISO/IEC 24778:2024（第二版）；逐项覆盖见 README「目标标准与交付范围」与 `docs/CONFORMANCE.md` 第 0 节。

## 环境

- MoonBit 工具链：要求 `moonc >= 1.0.0-rc3`。0.2.4 本地与 GitHub Actions 实测 `moon 0.1.20261218` / `moonc v1.0.0-rc3+59b6157b9`（`moon version --all`；早期版本曾在 `0.1.20261023` / `0.10.17` 与 `0.1.20261207` / `rc2` 验证）。注意新工具链已移除 `try?` 语法；`pub struct` 的全部字段用 `priv` 时会触发 `[0102] pub_struct_all_private` 提示（编译器给出的“去掉 pub”建议会把类型变成包私有，不能照做），本库 4 个句柄类型用 `#warnings("-pub_struct_all_private")` 显式保留全私有字段并在源码注释说明理由。CI 安装最新工具链并打印版本。
- 本仓库启用 `rr_moon_mod` / `rr_moon_pkg`（`moon.mod` 与 `moon.pkg` 为 DSL 而非 JSON）。
- 对拍脚本另需 Node（运行 js 目标 CLI）与 Python 3 + `zxing-cpp` + `numpy`。

## 日常命令

```bash
moon fmt                              # 格式化，提交前必跑
moon info                             # 刷新 pkg.generated.mbti
moon check --deny-warn                # 默认目标零警告
moon check --target js --deny-warn    # CLI 目标零警告
moon check --target all --deny-warn   # wasm / wasm-gc / js / native 类型检查零警告（CI 必跑）
moon test --target wasm               # 单元测试（29 条；CI 另跑 js / wasm-gc / native）
moon test --target js                 # 同一组 29 条（CI 另跑各目标 --release 与三平台矩阵）
moon run --target js examples/quickstart   # 独立示例（CI 同时跑 js 与 wasm）
python scripts/rs_reference.py --check  # RS 校验向量与测试钉住值一致
moon test --target wasm --update      # 仅在有意变更快照时使用（本仓库当前无快照测试）
```

## 模块布局

- `src/aztec/`：库本体，无 FFI、无外部依赖，仅 import `moonbitlang/core/encoding/utf8`。
- `examples/quickstart/`：无参数的可运行最小示例（演示编码、ASCII 解析、镜像解码与 GS1），`moon.pkg` 声明 `supported_targets = "js+wasm"`，避免无 C 编译器机器在 `moon build --target all` 时链接 native 可执行文件。
- `cmd/main/`：js-only CLI（读 `process.argv`），`moon.pkg` 声明 `supported_targets = "js"`，
  所以 `moon check --target all` 不会试图为 native 编译它。
- `scripts/`：不参与构建的验证脚本；`verify_zxing.py` 会执行 `moon build --target js`
  并用 `node _build/js/debug/build/cmd/main/main.js` 驱动 CLI。

## 改动时的顺序建议

1. 改动 `src/aztec/*.mbt` 后先 `moon fmt && moon info && moon check --deny-warn`。
2. `moon test --target wasm`。
3. 如果动了编码器、解码器、模式表或 RS：跑 `python scripts/verify_zxing.py`，
   确认「A 28/28、B 28/28、文本 24/24」三项仍为满；`C` 的两项（逐位一致 7/18、同尺寸
   15/18）是观测值，变化时更新 `README.md` 与 `docs/CONFORMANCE.md` 的数字。
4. 若新增了固定测试向量：把它的来源写进 NOTICE / CONFORMANCE（第三方生成物必须披露）。

## 黄金向量的来历

- 15×15 与 19×19 矩阵、53×53 与 113×113 的指纹：来自同一份输入分别跑本实现与
  zxing-cpp 3.2.2，确认两边矩阵逐模块相同后，把本实现的 `to_ascii(0)` 抄进
  `encode_test.mbt` / `decode_test.mbt`。
- RS 校验字节：跑 `python scripts/rs_reference.py` 得到（同仓库的 Python 第二实现，
  同一作者编写，非第三方权威），抄进 `rs_wbtest.mbt`；CI 用 `--check` 确认测试里
  钉住的数值与脚本输出仍一致。

## 打钩子

```bash
git config core.hooksPath .githooks
```

`.githooks/pre-commit` 只跑 `moon check` 与 `moon test --target wasm`（与 CI 的前两步一致，
保持足够短，不会让人想绕过）；zxing 对拍留在 CI。
