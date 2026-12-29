# 上大人家庭版发布

首次在手机上安装 `build/shangdaren-update.apk`。包名 `com.shangdaren.game`，版本 1.7，versionCode 7。使用本机原调试签名覆盖普通版，保留原设置。旧的独立 V3 包名以 .v3 结尾，系统会将它当成另一个应用。不要为升级而先卸载旧版。

需要重新构建 APK 时使用 [Android 构建脚本](../training/README.md#android-合并版)，它会打包 Rust 原生库。直接用 Godot 导出预设构建 APK 会缺少该库。引擎、原生代码、权限、启动器、公钥或项目级设置发生变化时重新发 APK。新底包与旧补丁不兼容时，同时换掉启动脚本里的缓存目录、频道、远程路径和发布脚本里的频道，并递增 versionCode。

## 1.7 统一客户端

首页可选单机练习和好友对局。旧「上大人联机」包名为 com.shangdaren.online，不能被正式包覆盖，旧账号、战绩与房间凭证也不会自动复制。以后只分发 shangdaren-update.apk。1.7 启动时跳过已内置的热更新（截至 1798548887），新补丁仍走原频道。

## 单机牌友

单机在清江茶室点左右两席换人，选择对侧已入座的牌友会交换座位。设置里的单机牌友在下次匹配时生效。首次安装默认凌锋、松隐。已有设置优先沿用原策略作为右席。V3 模型导入只影响本地未央和提示。

V4 和 V6 需要 1.6 或更高版本的原生库。旧底包收到兼容热更新后仍可选择 V1 至 V3，覆盖安装 1.7 可解锁新策略。新策略只在家庭规则签名匹配时启用。更新权重需要重编桌面、Android 和服务端。单独发布 family.sdr 不改变 V4 或 V6。

## 日常发布

在加载了 ~/.zshrc 的终端，从仓库根目录执行。依赖 Python 3、OpenSSL 和 Godot 4.8。首次运行在 build/cos-env 创建虚拟环境安装 COS SDK。

```sh
./publish.sh --status     # 查看已签名的线上清单
./publish.sh --dry-run    # 本地导出 game.pck、game.index 和 latest.json，不上传
./publish.sh              # 默认发布文件索引和全量包，包含当前内置模型
./publish.sh --full       # 本次强制所有客户端下载全量包（已有同一包时复用）
./publish.sh --ai         # 仅更新 godot/models/family.sdr，保留当前游戏包
./publish.sh --rollback   # 切回上一次发布的组合，再执行一次可切回来
./publish.sh --builtin    # 撤掉所有远程覆盖，使用 APK 内置版本
```

完整包约 47 MiB，独立模型约 214 KiB。完整发布会清除独立模型覆盖。手动导入的模型优先，选择“用内置”可取消手动覆盖。上传前先运行模型和牌桌测试。一次只运行一个发布任务。

## 文件级差分

1.3 起，签名清单包含可选的 index 字段。1.2 仍按原方式下载全量包，需要覆盖安装一次 1.3 才能使用差分。旧清单、旧版回滚目标和 --full 发布都可以直接使用。

发布端读取 Godot 4.8 导出的 PCK v4，生成包含每个文件路径、偏移、长度、SHA-256 以及包头和目录的索引。当前索引约 24 KB。每次发布仍向 COS 上传完整新包，节省的是手机的下载流量。若导出格式不支持或索引超过 2 MiB，发布端只发全量包。

手机验证索引后，从当前挂载的资源中复制相同文件。新增或变更的文件通过 HTTPS Range 从目标 PCK 读取。可直接跨版本更新，无需历史补丁链。按文件下载，修改单个大文件仍需下载该文件的全部内容。手机本地会重建完整 PCK，更新期间需额外容纳新包和最大的变更文件。

索引无效、需要超过 64 个范围请求、差分不省流量、服务器没有返回 206、重建失败或整包校验不通过时，自动尝试一次全量下载。两条路径都按签名清单验证最终文件，失败时保留当前稳定版。迁移到自定义域名或 CDN 时，需保留 Range 支持才能继续使用差分。

每次冷启动先用本地内容进入游戏，联网检查在后台进行。下载成功后完全退出再打开才生效。从后台切回前台不会重载。撤回也遵循这一流程。启动先验签并检查文件大小和 SHA-256。首次加载新版本后，牌桌初始化完成并运行两秒才确认成功。提前中断会在下次启动退回上一次稳定版本或内置版本，该版本号不会自动重试。之后才暴露的问题需手动发布修复或撤回。

设置右上角显示已生效的签名清单版本号，可与 `./publish.sh --status` 的 `revision` 核对。下载完成后，大厅或牌桌会提示重启，设置底部保留待启用版本。首次升级到包含提示功能的版本时，旧版仍会静默下载，完全退出再打开后可看到更新成功提示。

## 存储与密钥

使用环境变量 COS_SECRET_ID、COS_SECRET_KEY、COS_REGION、COS_BUCKET。独立目录 shangdaren/v1/，不使用其他项目的 COS_PREFIX。文件需要能经 HTTPS 匿名读取，写入限发布者。发布脚本不修改桶权限，先传内容再替换 latest.json。历史对象保留用于撤回。迁桶时已安装的客户端仍会请求旧地址，需要保留旧地址并同步对象，或发新 APK。

更新签名私钥在 ~/.config/shangdaren/update.pem。请离线安全备份它和本机原 APK 签名证书。客户端只带 godot/update.pub。丢失更新私钥将需要重新安装含新公钥的底包。

离线测试使用临时签名密钥，覆盖篡改、试运行中断和文件损坏。

```sh
build/cos-env/bin/python release/test_update.py
# 先运行 ./publish.sh --dry-run 生成 build/game.pck，以下测试只访问本机 HTTP 服务
build/cos-env/bin/python release/test_delta.py
godot --headless --path godot --script tests/test_mobile_policy.gd
godot --headless --path godot --script tests/test_ui.gd
```
