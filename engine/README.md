# 上大人 Rust 对局引擎

在仓库根目录执行。独立核心只依赖 Rust 标准库，已在 Rust 1.92 和 1.95 上测试。构建时读取仓库里的 enshi、classic 和 legacy 三份规则资源，修改后要重新编译。

```sh
cargo test --release --manifest-path engine/Cargo.toml
cargo build --release --locked --manifest-path engine/Cargo.toml
engine/target/release/sdr v2 100000 24 enshi 42
```

命令参数依次是策略（v1、v2、random）、总局数、线程数、玩法（enshi、classic、legacy）、起始种子。每局使用起始种子加局号，与线程数无关。decisions 只统计有多个合法选择的决策，wins/draws 依次为三个座位的赢局数和流局数。每局由座位 0 坐庄。enshi 使用家庭玩法，classic 使用固定精牌，legacy 使用六组两对。统计不包括 UI、训练、样本写盘。

## 牌桌接入

关闭游戏后在 macOS 或 Linux 源码工作区运行以下命令。可选扩展使用 godot-rust 0.5.6，需要 Rust 1.94+。首次构建需要下载依赖。核心 CLI 无此要求。

```sh
engine/install.sh
godot --headless --editor --path godot --import
godot --headless --path godot --script res://tests/test_native.gd
godot --headless --path godot --script res://tests/test_engine.gd
```

安装脚本生成本机的 godot/.sdr/。移走该目录并重启可停用。SdrGame 开局校验玩法签名，匹配时使用 Rust 生成动作、裁决、推进和选择 V1/V2 动作。脚本保留演出数据、牌组拆解和复盘接口。未安装扩展、规则签名不符、直接改写演示局面、脚本 fork 分支和 Android 导出继续使用脚本逻辑。暂未打包手机原生库。独立核心只支持仓库现有三种预设，不能解析任意 Godot 资源。

## 对照与测速

先完成 Godot 导入。以下命令不依赖原生扩展。trace 仅支持一个线程，逐行输出起始牌序、各座位动作选择及最终结果。文件包含完整暗牌，不能直接作为模型观测。

```sh
engine/target/release/sdr v2 20 1 enshi 42 trace > /tmp/sdr.trace
godot --headless --path godot --script "$PWD/engine/verify.gd" -- /tmp/sdr.trace enshi v2
python3 engine/benchmark.py 24 36
python3 engine/benchmark.py 32 36
```

verify.gd 逐决策核对手牌计数、未见数、合法动作顺序、V1/V2 选择和最终结算。random 直接回放动作。benchmark.py 按工作线程数和每线程局数进行同牌序测试，核对总决策数和胜负统计。脚本端含进程启动和初始牌序读入，Rust 端计时从启动工作线程开始并包含洗牌。短测加速比表示整套模拟流程的差异。

旧版固定精牌测速，24 核 32 线程 Linux PC，Godot 4.7，Rust 1.92 release，三家恩施 V2，种子 42，低优先级运行。

| 并行度 | 同牌序局数 | Godot 秒 | Rust 秒 | 加速 |
|---|---:|---:|---:|---:|
| 24 | 864 | 17.720 | 0.250 | 70.9 倍 |
| 32 | 1152 | 21.045 | 0.276 | 76.2 倍 |

长批次纯 Rust 24 线程 100000 局用时 24.023 秒，32 线程 300000 局用时 58.075 秒。实际吞吐随 CPU 频率、其他负载及牌局分布变化。

## 核心接口

- Game::new 接收完整牌序，末尾先发。enshi 以牌序首张翻精，保留全部 96 张。每局精字通过 Game::jing_tile 和 View.jing_tile 读取。Game::clone 复制独立分支，共享不可变规则。
- Game::actors 和 Game::view 提供响应者与隔离的本座观测。Game::step 整批校验，非法动作返回 false。发牌和摸牌传空切片。
- Game::play 接收选择合法动作下标的回调，供自对局使用。回调必须返回有效下标。每个线程复用一个 Strategy，避免重复分配动态规划表。模型只应收到 View。
- 字种编号 0 到 23，胡息使用半胡整数。ResultInfo.hu 除以 2 得到实际胡息。胜者和自摸标志单独返回。
