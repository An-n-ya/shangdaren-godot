# 清江牌桌

在 Godot 4.8 中运行 `godot/project.godot`，点击「开始对局」。三张题字长牌收拢、翻扣到牌堆上，镜头随之俯向桌面。在「设置 → 手牌握法」中拖动滑杆，可分别调整手牌弧度、列内紧凑度和列间覆盖度。封面和房间展示示例牌，牌局中直接预览自己的手牌。点击「完成」保存，点击「取消」还原。开启「减少动画」可跳过开场。固定牌例可以从仓库根目录直接启动。

```sh
godot --headless --path godot --import
godot --path godot -- --demo=desk
godot --path godot -- --demo=claim
```

![Godot 平铺模式](table.png)

## 编辑模型

用 Blender 打开 `Qingjiang.blend`，按 F12 从玩家视角渲染。贴图已打包。场景单位为分米，长牌宽 29 mm、长 118 mm、厚 0.8 mm。牌桌和长牌导出到 `godot/assets/desk`，游戏只依赖 GLB、贴图和材质。每种牌字共用同一张图集上的一个格子。更换字模时同时检查 `Rules.CHARS` 的顺序。

玩家手牌、明组、弃牌和动画共用 `desk_3d.gd` 的透视相机。手牌由 `hand_grip.gd` 计算每列的位置和倾角，再反投影到相机前方。相邻列从左到右、同列从上到下依次叠放，点击检测按相反顺序进行。弃牌使用独立随机源，根据局号、出牌座位、牌字和牌河位置确定摆位。新牌通过相交检测确定高度，吃碰取走最上面一张。这里用固定落点和插值动画模拟出牌，不计算纸张弯折和弹跳。

![Blender 桌心近景](detail.png)

## 重新生成

只更新牌面时，将 24 张《孔乙己》实拍放在仓库根目录的 `assets/`，按牌字命名为 JPG。当前这套实拍的「土.jpg」对应「七十士」的「士」。脚本按照片方向提取两端字印和角字，生成对局、封面、规则说明与结算共用的图集。

```sh
python3 art/textures.py --faces-only
godot --headless --path godot --import
```

以下步骤会覆盖对应的贴图、布景、模型和 Blender 文件。手动修改的模型请先另存。只调整玩法或界面时不需要重新生成。生成环境使用 Python 3.13、Pillow、NumPy 和 Blender 5.3。

```sh
python3 art/textures.py
godot --headless --path godot --import
godot --headless --path godot -s res://tools/export_desk.gd
blender -b --factory-startup --python-exit-code 1 -P art/model.py
godot --headless --path godot --import
godot --headless --path godot -s res://tests/test_desk_3d.gd
```

`layout.json` 由固定牌例导出，包含相机和每张牌的实际变换。运行游戏时不读取它。Blender 使用 Cycles 和面光源，Godot 使用实时灯光与接触阴影，曝光会有差异。
