# Pip's Isles · 皮普群岛

在 Steam 标准版 Godot 4.8 打开项目，等待首次导入完成，按 **F5** 进入海图。可用数字键、底部按钮切换，也可以在编辑器里单独打开任一入口按 **F6**。

**WASD** 航行，点击海面指定航点。靠岸时皮普会下船，走到星星旁即可收集。点击右上角地图也能选航点。**G** 切换种子并重置探索。方向键平移小地图，滚轮或 **+ / −** 缩放，**Home** 复位。

| 键 | 示例 | 玩法与实现 |
| --- | --- | --- |
| 1 | [Chart](minimap/minimap-test.tscn) | 航行并点亮纸上的岛。小地图重写 `draw_room`，从主地图读取探索状态。 |
| 2 | [Fog](fog_of_war/fow-test.tscn) | **R** 重置，**U** 揭开全图，**V** 切换迷雾。离开视野后已探索部分变暗。 |
| 3 | [Streaming](loadable/loadable_test.tscn) | 驶向浮标装入岛屿，驶远后卸载。顶部显示实际装载数。每座岛独立拥有[场景](loadable/payload.tscn)和瓦片层。 |
| 4 | [Tiles](custom_renderer/edgar_renderer_2d.tscn) | **空格** 切换岛屿和瓦片。瓦片模式按 **V** 可查看墙体遮挡，**R** 重置探索。青色线段是门，金色星号标出枢轴。查看[瓦片后处理](custom_renderer/custom_renderer_2d.gd)。 |
| 5 | [Graph](random_graph/random_graph_test.tscn) | **G** 生成 1–3 个岛的随机链。系泊环是边界房间，气球是普通房间，绳索来自图的边。点击气球前往对应的岛。[图构建](random_graph/random_graph_test.gd) · [航线绘制](random_graph/air_route.gd) |
| 6 | [Scenes](scene_2d/scene_room_level_test.tscn) | 用 [Godot 房间模板](shared/scene_room.tscn)生成双港。[吊桥](scene_2d/door_bridge.gd)跨在两扇门对齐的位置。**空格** 查看几何与开口。 |
| 7 | [Co-op](network/network_test.tscn) | 在同一台机器运行两个窗口，都按 **7**。一个按 **H** 开房扮演小猫 Pip，另一个按 **J** 加入扮演海獭 Nori，**C** 离开。房主通过回环 ENet 同步种子与星星，双方须使用相同版本和内核。默认端口 12345。 |

![Steam Godot 中的本机双人联机实景](../docs/images/signal-flags.png)

## 从哪里改

- [共享场景](shared/voyage.tscn)和[控制脚本](shared/voyage.gd)把生成布局投影到海面。房间中心决定岛屿位置，图层 1 是边界环。插画只表现位置，瓦片视图显示真实的房间几何。示例允许自由航行，没有用碰撞体限制移动。
- [房间图](shared/level.edgar-graph)可在 Edgar 编辑器中打开。新增模板后用 **Add room** 加节点、拖动端口连线，选中一个 **Pivot** 再保存。
- [手写 SVG](shared/ink/)包含角色、岛屿、建筑、波浪、界面与瓦片。灯塔、茶屋和风车由[岛屿脚本](shared/island.gd)组合。收集音效由 [GDScript](shared/chimes.gd) 合成。
- 在自己的项目里只需安装 [Edgar 插件](../addons/edgar.godot/reference.md)。示例、Vest 以及上面的航海玩法均为开发仓库内容。
