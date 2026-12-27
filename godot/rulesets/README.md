# 修改玩法

默认玩法是 [家庭玩法](上大人规则.md) `enshi.tres`。六组加一对或同一句中的两个不同字，庄闲均需至少 12 胡。庄家起手 20 张，闲家各 19 张，牌墙剩 38 张。每局翻一个字作精，上和精各计 4 胡，翻上时每张计 8 胡。普通句和收尾两张的基础分为 0 胡。接胡可补克、对子或同句异字。可以碰、明抛、暗抛，禁止吃和补抛。

`classic.tres` 保留固定上大人精牌、六组一对、吃碰杠和叠加计分的玩法。`legacy.tres` 保留旧版六组两对、庄 12 胡、闲 11 胡，关闭杠。

在 Godot 中复制一个资源，选中副本并在 Inspector 调整参数。打开 `scenes/Main.tscn`，把副本拖到根节点的 **Rule Set** 属性，重新运行场景。引擎创建时复制资源并生成牌型表，每次开局按本局精字生成计分表。代码里可用 `SdrGame.new(preload("res://rulesets/legacy.tres"))` 创建指定玩法的牌桌。

| 参数 | 含义 |
| --- | --- |
| `win_groups`、`win_pairs` | 原句、克或杠的总组数、对子数。每抛四张只占一组。允许同字四张作两对。 |
| `allow_mixed_pairs` | 允许用同一句中的两个不同字代替一对，例如「福寿」。每张按精牌规则单独计分。 |
| `copies_per_tile`、`games_per_room` | 每字张数、每桌局数。庄家发齐胡牌张数，闲家少一张。 |
| `dealer_min_hu`、`player_min_hu` | 庄家、闲家的起胡线，含等号。 |
| `scoring_rounds` | 牌组基础分适用轮号，默认全部八轮。轮号从 0 到 7，依次为上大人、孔乙己、化三千、七十士、尔小生、八九子、佳作仁、福禄寿。可不连续。 |
| `sequence_hu`、`exposed_sequence_hu`、`concealed_triplet_hu`、`exposed_triplet_hu`、`gang_hu`、`exposed_gang_hu` | 暗句、明句、暗克、明克、暗抛、明抛的基础胡息。接胡时补成的牌组沿用暗组计分。 |
| `flip_jing` | 开局翻精。翻精玩法下 `concealed_jing_hu` 决定精牌每张分值，明暗同分。同字组按单张分计，三大、三人未翻精时均为 4 胡。 |
| `jing_rounds`、`exposed_jing_hu`、`concealed_jing_hu` | 固定精牌玩法的精牌轮号及每张明、暗精牌分。对子与散牌中的精牌也计分；与牌组基础分相加。胡息支持 0.5 的增量，AI 内部用整数半胡单位。 |
| `allow_peng`、`allow_chi`、`chi_only_previous` | 是否允许碰、是否允许吃、吃牌是否限上家。 |
| `allow_gang`、`allow_added_gang` | 是否允许抛、是否允许碰后补抛。家庭玩法关闭补抛。 |

每次抛后由同一玩家补摸一张，可以自摸、继续抛或出牌。牌墙空时不可抛。实际胡牌张数为 20 加上已抛的组数。结算中的 `roots` 是胡数除以 4 的折算值，保留半根。

牌桌固定为三人、八轮、每轮三字。配置不会自动调整起胡线，请检查目标玩法能否达到指定胡数。规则速查和结算读取当前牌桌的配置。命令行中使用预排牌例的录屏演示（如 `--demo=lose`）使用 `classic.tres`。真实发牌、试打和规则速查仍使用场景所选资源。

## 验证

在仓库根目录运行以下命令。首次检出先执行导入，之后可直接运行各测试。

```sh
godot --headless --editor --path godot --import
godot --headless --path godot --script res://tests/test_rulesets.gd
godot --headless --path godot --script res://tests/test_rules.gd
godot --headless --path godot --script res://tests/test_strategy.gd
godot --headless --path godot --script res://tests/test_ui.gd
godot --headless --path godot --script res://tests/test_table_feedback.gd
godot --headless --path godot --script res://tests/test_desk_3d.gd
godot --headless --path godot --script res://tests/test_engine.gd
```

改动默认玩法时，同步更新测试中明确针对该玩法的预期牌例。新增配置可在 `test_rulesets.gd` 的 `_check_waits()` 中加入一副已知胡牌和预期分值，测试会逐字移除一张，再核对两版 AI 给出的全部听口和胡息。

## 同步对局与策略接入

`scripts/round_engine.gd` 保存一局的状态。引擎继承 `RefCounted`，不用挂到场景树。下面的代码可以直接放在 GDScript 中运行。

```gdscript
const RoundEngine := preload("res://scripts/round_engine.gd")
const Strategy := preload("res://scripts/strategy.gd")

func play_one() -> Dictionary:
    var engine := RoundEngine.new(Rules.new())
    var ai := Strategy.new(engine.rules)
    engine.start()
    while engine.result == null:
        var actions := []
        for seat in engine.actors():
            var view := engine.decision_for(seat)
            actions.append(ai.decide(view, Strategy.Level.V2))
        var event := engine.step(actions)
        if event.is_empty():
            push_error("本步操作无效")
            return {}
    return engine.result
```

- `start()` 洗牌。也可以传入完整牌序，数组末尾为第一张发出的牌。家庭玩法以数组首张翻精，仍可摸到这张牌。保存初始牌序和每一步的动作即可重放。牌序不合法时返回 `false`，原局不变。
- `actors()` 指出本步需要作决定的座位。发牌、摸牌时返回空数组，直接调用 `step()`。出牌时一人选择，响应时另两家各选一次，包括过牌。
- `legal_actions(seat)` 返回动作字典。使用其中的原始动作提交给 `step(actions)`。可自摸时选择自摸、可用的杠或过，过后进入只能出牌的阶段。吃碰后同样只能出牌。
- `decision_for(seat)` 返回策略所需的数据副本。策略读取本家手牌、明组、未见数、起胡线、精字 `jing_tile` 和可选动作。传给策略的视图不含其他座位的暗手或牌墙。
- `step(actions)` 先校验整批动作，再统一裁决。家庭玩法优先级从高到低为胡、抛、碰，同级按座位编号从小到大。本家编号为 0。空字典表示本步被拒绝，牌局不变。
- `fork()` 返回包含完整牌墙和暗手的独立分支，共用本桌规则和牌型表。用它推演假设行动时，把规则视为只读。实际 AI 决策仍应使用座位视图，避免读取对手暗手。
- `scripts/game.gd` 中的 `SdrGame` 负责输入、确认、超时、动画节奏和下一局。可监听 `round_event` 观察发牌、摸牌、弃牌、响应和结算事件。该事件流包含暗牌信息，只适合本地演出和调试。

运行 `godot --headless --path godot --script res://tests/test_engine.gd` 可验证非法输入、响应冲突、分支隔离、自对局和牌桌控制器重放。
