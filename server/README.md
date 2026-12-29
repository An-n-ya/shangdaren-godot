# 上大人好友对局

从 1.7 开始，单机练习与好友对局共用「上大人」正式包 `build/shangdaren-update.apk`（`com.shangdaren.game`），共用签名热更新。旧联机测试包属于独立应用，其档案和房间凭证不会自动迁移。两台手机都可以在首页点头像改昵称。重名时牌桌自动附上座号。

1. 房主点「好友对局」→「创建房间」，把六位房间号告诉朋友。
2. 其他人点「好友对局」→「输入房间号」，输完点「加入」和「准备」。
3. 房主点「开始游戏」。房主在开局前点底部「换人」选择补位牌友，默认松隐。两人开局自动补位，续局沿用本桌选择。想三人玩，请等第三人准备后再开始。
4. 结算后，客人先点「准备下一局」，房主再点「开始下一局」。想换人时离开并新建房间。

恩施绍胡使用当前家庭规则，禁吃、无补杠。每回合 60 秒，响应 30 秒，只有过牌选项时自动过。超时由服务器代选。掉线后自动重连，服务端确认掉线 60 秒后按需托管。局中点设置里的「离开并托管」，AI 会立即接手并保留原座位。回到首页或重开应用后，点「好友对局」→「返回上次房间」即可接回。成功创建或加入其他房间后，原座位交给 AI，输错房间号仍可返回。牌局结束后，托管座位额外保留 120 秒。候场或结算时点「离开房间」直接释放座位。

## 牌友

候场时房主发送 `{"op":"bot","bot":4}`，服务端在所有快照的 bot 字段同步固定编号。0 小满 V1、1 砚书 V2、2 未央 V3（服务端内置 family.sdr）、3 凌锋 V4、4 红绡 V6 WinFocus、5 松隐 V6 ZeroSum2x。真人超时和断线托管继续使用 V2。客户端无需上传权重。

## 数据与限制

- 服务端用现有 Rust Game 决定合法动作、同步响应优先级和输赢。座位 0 为庄家。客户端按本家视角显示，下方始终是本人。发牌直接呈现手牌，后续动作沿用本地演出。
- 每桌在单进程内存中维护。服务重启会清空牌桌，等待或结算时离线超过 120 秒释放座位，无人或 2 小时未推进的房间回收。联机不修改单机积分和战绩。
- 手机用随机生成的 32 字节凭证恢复座位，保存在应用私有目录的 `user://online.cfg`。不要分享该文件。卸载或清除数据会失去身份。房间号只用于入座，知道房间号的人都可在开局前加入。
- 每次变更按座位生成快照，终局前不发送牌墙内容和对手手牌。真人动作用 step 和引擎动作编码提交，座位由连接决定。服务端在内存中保留本局初始牌序和按服务端座次排列的操作编码，仅在结算时随快照发给本桌玩家，下一局开始时清空。点「回放」可从头查看本局，房主开启下一局时自动回桌。旧版服务端未提供回放数据时，客户端隐藏此入口。客户端每 5 秒发心跳，服务端连续 18 秒没有消息判为断线。

## 本地开发

仓库根目录运行。服务监听 `127.0.0.1:17846`，另开终端运行测试。Node 需要内置 WebSocket。

```sh
cargo test --locked --manifest-path server/Cargo.toml
cargo run --locked --manifest-path server/Cargo.toml
node server/smoke.mjs
godot --headless --path godot --script res://tests/test_online.gd
godot --headless --path godot --script res://tests/test_online.gd -- ws://127.0.0.1:17846/shangdaren/v1 3
```

将测试 URL 换成 `wss://annya.cn/shangdaren/v1` 可跑公网测试。Node 脚本也支持用第一个参数指定 URL。测试会临时开桌、断开房主再接回、自动打完、续局并退出。Godot 测试使用独立游客文件。

按 [Android 构建说明](../training/README.md) 准备环境，使用统一构建脚本。例如已交叉编译时运行

```sh
engine/android.sh engine/bridge/target/aarch64-linux-android/release/libsdr_bridge.so
```

## 运维

Debian x86_64 主机使用 systemd 单元 `sdr-online.service`，以临时非特权用户运行。Nginx 在 annya.cn 的 HTTPS server 中 include `/opt/sdr-online/location.conf`，仅代理精确路径 `/shangdaren/v1`。限速区在 `/etc/nginx/conf.d/sdr-limit.conf`。原站点配置备份在 `/opt/sdr-online/annya.cn.before`。无需开放新公网端口。

在 macOS 上构建 Linux 静态程序

```sh
rustup target add x86_64-unknown-linux-musl
CARGO_TARGET_X86_64_UNKNOWN_LINUX_MUSL_LINKER=rust-lld cargo build --locked --release --target x86_64-unknown-linux-musl --manifest-path server/Cargo.toml
```

更新时将 `server/target/x86_64-unknown-linux-musl/release/sdr-online` 上传到主机的 `/opt/sdr-online/next`。用 `ss -Htn sport = :17846` 检查连接，选择无人游戏时替换并重启。以下在服务器执行。

```sh
cd /opt/sdr-online
cp -p sdr-online previous
mv next sdr-online
systemctl restart sdr-online
systemctl status sdr-online
journalctl -u sdr-online -n 30
```

恢复上一版本时把 previous 复制到 next 再替换并重启。下线时从站点配置移除联机 include，移走对应限速区配置，通过 `nginx -t` 后重载 Nginx，再执行 `systemctl disable --now sdr-online`。保留站点其余修改。
