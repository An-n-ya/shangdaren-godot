# SDRNet V1 训练和规则试验

1.6 的新牌友采用训练分支 4306842 的 V4 与 V6。权重来源见 models/v4/report.json 与 models/v6/v6_report.json，移动端与服务端共用 engine/src/bots.rs。以下命令在仓库根目录执行。Mac 工作区已有 training/.venv，远程实验目录用 env。全新环境可用 Python 3.12、Rust 1.92+，安装 NumPy、PyTorch 后运行构建脚本。本次 Linux 使用 torch 2.16.0+cu132、numpy 2.5.5。独立采集不需要 Godot 或 GPU。

```sh
source training/.venv/bin/activate
training/build.sh
python training/test_pipeline.py
python training/play.py training/checkpoints/v2/bc.pt --device cpu --deals 30
```

## 分值还在变化时

1. 复制 profiles.json，修改 current 下的胡息。未写出的字段沿用编译时的 enshi.tres。如果修改了 .tres，需要重新执行 training/build.sh。调整训练用 JSON 不影响游戏。
2. 用已有模型先评测。给 play.py 加上 --profiles 新文件路径，程序按新规则同时计算合法动作、模型输入、V2 对手和最终收益。默认从权重内读取训练时的配置。
3. 如需微调，用新配置重新生成小批数据，保留适当比例的旧规则。使用 train.py --init 读取旧权重，初始学习率降到原来的十分之一。旧动作受旧计分影响，不能只换最终奖励。不同版本存到不同目录。
4. 按同一批未训练牌序比较新旧模型，换一批种子再确认。holdout 权重必须为零且不能与训练签名相同。若多次据此调参，需要换一组新的留出规则。不要把随机换分值当成验证真实地方规则的依据。

```sh
cp training/profiles.json training/trial.json
# 编辑 trial.json，例如在 current 中加入 "sequence_hu": 2.5
python training/play.py training/checkpoints/v2/bc.pt --profiles training/trial.json --deals 300
python training/collect.py training/runs/trial-data --profiles training/trial.json --games 50000 --seed 2000000
python training/train.py training/runs/trial-data training/runs/trial --init training/checkpoints/v2/bc.pt
python training/play.py training/runs/trial/bc.pt --deals 300
```

支持庄闲起胡线、暗句、暗克、明句、明克、暗抛、翻精单张分、明抛。数值按胡填写，范围 0～99，步长 0.5。这里只对恩施玩法做数值变化。调整牌种、精牌身份、组对结构或动作类型时，需另行修改规则和编码并重新验证。游戏端起胡线字段仍为整数。

## 从头复现

```sh
python training/collect.py training/runs/million --games 1000000 --seed 100000 --workers 12
python training/train.py training/runs/million training/runs/base
python training/play.py training/runs/base/bc.pt --updates 20 --batch 512 --output training/runs/base/ppo.pt --deals 400
python training/validate.py training/runs/base/bc.pt training/runs/base/ppo.pt
for stage in bc ppo; do
  python training/play.py training/runs/base/$stage.pt --seed 50000000 --deals 1500
done
```

训练和评测默认用 CUDA，无 GPU 时加 --device cpu。采集默认 12 线程。原实验使用 32 线程，温度采样最高达 100°C，不建议未经散热检查持续满载。线程数改变分片和训练顺序，不改变每局牌序。训练使用按局号分配的不同种子，按分片打乱。模型存档可用于微调，未保存优化器状态。

## 家庭玩法模型

内置 `family.sdr` 从 v1 PPO 权重开始，用新规则 V2 的 18,000 局样本微调 4 轮。独立的 500 副牌上，模型与 V2 选牌一致率为 80.9%。另用 150 副牌轮换三席对战 V2，450 局中胜 133 局，流局 48 局。

```sh
python training/collect.py training/runs/family-data --games 18000 --workers 6 --seed 82000000
python training/train.py training/runs/family-data training/runs/family --device cpu --batch 4096 --epochs 4 --init training/checkpoints/v1/ppo.pt
python training/validate.py training/checkpoints/v2/bc.pt --device cpu --deals 500 --seed 87000000
```

## 旧版固定精牌实验

[原始记录](checkpoints/v1/)包含采集清单、两个模型和评测日志。V1 共享八轮的局部编码器，54,807 个可训练参数。训练 1 个 epoch，之后 PPO 使用 20 批各 512 局的完整自博弈，每批更新两轮。PPO 采样动作，评测取最大合法策略概率。V2 对战中每副牌固定两家 V2，候选轮换三个位置。同一副牌的三次结果相关。

| 规则 | V2 基准 | 模仿版 | PPO 版 | PPO 平均带符号胡息 |
|---|---:|---:|---:|---:|
| 当前 | 31.98% | 31.56% | 32.18% | -5.045 |
| 留出组合 | 32.20% | 31.49% | 32.51% | -5.536 |

每个模型每组 1,500 副牌、4,500 局，含流局。三家 V2 使用相同牌序，按每副牌三个座位计算基准。差距小，暂无稳定超越 V2 的证据。留出组合只检验这组分值。独立专家数据上，当前规则模仿版动作命中率 89.71%，价值均方误差 0.828，常数均值预测误差 0.933。

训练收益采用本座胡牌取正、他家胡牌取负、流局为零，按实际胡息除以 16。它沿用游戏的本家视角，三家平均可以为负。价值头预测该收益，不能直接解释成胜率。Q 头仅监督真实采取的动作，未经搜索校验的其他动作估值不适合直接判定失误。

## SDR1 数据格式

每条 128 字节，仅记录有多个合法选项的决策。前 120 字节由离线采集和在线环境共用的 Rust 编码器生成。依次为手牌 24、未见数 24、本座明组及杠 24、弃牌、杠动作及翻精标记 24、规则签名 18、本座、牌墙余量、响应牌加一、特殊动作位、出牌座加一、组数。家庭玩法中第 72～95 字节的低三位依次表示可弃牌、可暗抛、该字为本局翻精。签名第 9 字节为 2，最后一项为明抛分。末 8 字节依次为动作、胜者（3 表示流局）、小端 u16 半胡数、u32 局号。动作 0～23 弃牌、24～47 暗杠或补杠、48～52 过吃碰明杠胡。模型不读取局号、结果、他家暗手或牌墙顺序。

## Android 合并版

包名 com.shangdaren.game，ARM64，首次使用默认凌锋、松隐和两人对比。APK 使用本机调试证书签名，适合直接安装测试。正式商店发布需另行配置签名。可覆盖安装普通版，原独立 V3 包的数据不会自动迁入。见[热更新说明](../release/README.md)。

在设置中切换对手和提示。金色牌框指向未央推荐的弃牌，顶部同时显示未央与砚书的建议。导入按钮通过系统文件选择器读取 .sdr 文件，用内置可撤销替换。文件仅包含固定形状的权重、版本、规则签名和校验和，不包含 Python 或可执行脚本。校验和用于发现损坏，不能证明来源，请只导入自己导出的模型。模型与玩法签名必须完全一致。规则不匹配或推理失败时走 V2。替换同规则同结构的权重无需重打 APK。

从仓库根目录构建，桌面先运行 engine/install.sh。Android 需要 Godot 4.8 的导出模板、Android SDK、JDK、NDK 和 Rust 的 aarch64-linux-android 目标。构建脚本启用 16 KiB 页对齐。可指定 DEBUG_KEYSTORE、JAVA_HOME、ANDROID_HOME、BUILD_TOOLS。

```sh
source training/.venv/bin/activate
python training/export_mobile.py training/checkpoints/v2/bc.pt godot/models/family.sdr --version 2
python training/check_mobile.py
godot --headless --path godot --script res://tests/test_mobile_policy.gd
rustup target add aarch64-linux-android
ANDROID_NDK_HOME="$ANDROID_HOME/ndk/29.0.14206865" engine/android.sh
# 已交叉编译时也可用 engine/android.sh engine/bridge/target/aarch64-linux-android/release/libsdr_bridge.so
```

测试输出 build/shangdaren-update.apk。移动推理只取策略输出，按当前合法动作筛选。价值和 Q 头尚未接入玩家提示。
