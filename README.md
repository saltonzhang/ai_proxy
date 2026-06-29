# Codex GLM Proxy 一键安装

让 Codex 使用智谱 GLM 模型，无需翻墙。

## 快速开始

```bash
# 1. 进入目录
cd ~/.openclaw/workspace/codex-glm-proxy

# 2. 一键安装（替换成你的智谱 API Key）
./install.sh sk-你的智谱key

# 3. 重启 Codex App，开始使用
```

## 支持重复安装和跨电脑

脚本会自动：
- 停止旧进程
- 备份旧配置
- 覆盖安装
- 无冲突运行

在其他电脑上使用：
1. 把整个 `codex-glm-proxy` 目录拷过去
2. 运行 `./install.sh sk-新电脑的key`

## 管理命令

```bash
# 查看状态
./codex-glm-proxy.sh status

# 停止服务
./codex-glm-proxy.sh stop

# 重启服务
./codex-glm-proxy.sh restart

# 查看实时日志
./codex-glm-proxy.sh logs

# 测试连接
./codex-glm-proxy.sh test
```

## 工作原理

```
Codex App (Responses API)
      ↓
zhipu-proxy.js (8317 端口) ← 协议转换
      ↓
智谱 GLM (Chat Completions)
```

## 依赖

- Node.js (内置 http/https，无额外依赖)

## 文件说明

- `install.sh` — 一键安装脚本
- `codex-glm-proxy.sh` — 状态检查和管理
- `zhipu-proxy.js` — 核心代理脚本
