# Uli Engine Online Server (Rust + axum)

`online_server/`（Node.js）的 Rust 重写版本：保持原版 WebSocket 协议、HTTP 接口、房间逻辑、账号/好友/头像数据格式与联机玩法一致，同时改为基于 **Tokio 多线程运行时 + axum** 的异步架构，可充分利用多核 CPU。

## 功能

- 公共/密码房间、6 位邀请码、最多 8 人。
- 房间聊天、表情、大厅动作、皮肤、双人换边、踢人/封禁/转移房主。
- 选歌、Modchart 信息、`modStatus`/`modRequest`/`modAck`/`modComplete`、Host→Guest 分块中继。
- P2P 协商（`p2pOffer`/`p2pFallback`/`p2pDropUrl`）、语音信令与 WebSocket 二进制语音中继。
- 对局同步：`startMatch`、`enterPlayState`、`startSong`、`clockSync`、`fpsUpdate`、`playerEnded`、`matchResults`、`returnLobby` 等全部原版消息。
- 账号系统：注册/登录/Token、密码 scrypt 哈希、好友、个人资料、头像上传校验、举报、建议回复、Bug 上报。
- HTTP：`/`（健康检查/WebSocket 升级）、`/rooms`、`/api/avatar/:user`、`/api/suggestions/active`、`/api/suggestions/reply`、`/api/bug-report`。
- 本地 `accounts.json` 原子落盘，头像文件兼容原版 `data/avatars/` 布局。

## 多核/并发设计

- `#[tokio::main]` 默认按 CPU 核数启动多线程工作线程；可用 `TOKIO_WORKER_THREADS` 显式指定。
- 连接与房间使用 `DashMap` 分片并发访问，房间内状态用细粒度 `Mutex`，锁内只做内存操作，不做网络等待。
- 每个连接有独立的读写任务和固定容量 `mpsc` 发送队列；耗时 IO（账号落盘、头像读取、文件传输）不阻塞事件循环。
- 后台任务负责传输回收、服务器统计、Bug 上报缓存清理和版本清单刷新。

## 构建与运行

```bash
cd online_server_rust
cargo build --release
PORT=2567 DATA_DIR=../online_server/data ./target/release/uli-online-server
```

默认监听 `0.0.0.0:2567`，默认 `DATA_DIR=./data`（相对于启动目录）。如果要从旧 Node 服务平滑迁移，直接把 `DATA_DIR` 指向旧服务的 `data/` 即可复用账号、头像与举报数据。

开发调试：

```bash
cargo run
```

## 环境变量

| 变量 | 默认值 | 说明 |
|---|---|---|
| `PORT` | `2567` | HTTP/WebSocket 监听端口 |
| `DATA_DIR` | `./data` | 账号/头像持久化目录 |
| `TOKIO_WORKER_THREADS` | CPU 核数 | Tokio 工作线程数 |
| `VERSION_JSON` | 自动查找 | 指定本地 `version.json` 路径；否则尝试当前目录、上级目录、`online_server/version.json` |
| `RUST_LOG` | `uli_online_server=info` | 日志级别 |

## Docker

```bash
docker build -t uli-online-server-rust .
docker run --rm -p 2567:2567 -v "$PWD/data:/app/data" uli-online-server-rust
```

## 与原版 Node 服务的差异

- 未移植可选的 PostgreSQL（`DATABASE_URL`）远端数据库同步，以及原版账号的 GitHub 云端备份同步；当前使用本地 `accounts.json` 作为权威存储。
- 未移植默认关闭的 `ENABLE_EMERGENCY_DROP` 临时 `.upak` 中继端点。
- 以上均为可选扩展，不影响核心联机协议与本地账号/头像功能。

## 原版参考

- Node 服务端：`../online_server/server.js`
- 账号存储：`../online_server/accountStore.js`
