# Codex GLM Proxy — 一键安装指南

## 安装方式

### 方式 1: 联网一键安装（推荐）

```bash
curl -fsSL https://raw.githubusercontent.com/你的用户名/codex-glm-proxy/main/install-remote.sh | bash -s -- sk-你的智谱key
```

### 方式 2: 本地安装

```bash
git clone https://github.com/你的用户名/codex-glm-proxy.git
cd codex-glm-proxy
./install.sh sk-你的智谱key
```

---

## 发布到 GitHub

### 1. 创建仓库

```bash
cd ~/.openclaw/workspace/codex-glm-proxy

# 初始化 git
git init
git add .
git commit -m "Initial release: Codex GLM Proxy"

# 创建 GitHub 仓库后，替换下面的 URL
git remote add origin https://github.com/你的用户名/codex-glm-proxy.git
git branch -M main
git push -u origin main
```

### 2. 分享给别人

**分享这个命令：**
```bash
curl -fsSL https://raw.githubusercontent.com/你的用户名/codex-glm-proxy/main/install-remote.sh | bash -s -- sk-他们的key
```

---

## 文件说明

| 文件 | 说明 |
|------|------|
| `install-remote.sh` | 联网安装入口（curl 用的） |
| `zhipu-proxy.js` | 核心代理脚本 |
| `install.sh` | 本地安装脚本 |
| `codex-glm-proxy.sh` | 状态检查和管理 |
| `README.md` | 文档 |

---

## 安装流程

```
curl | bash
    ↓
下载所有文件到 ~/.codex-glm-proxy/
    ↓
运行 install.sh
    ↓
安装 proxy 脚本到 ~/.codex/
    ↓
配置 Codex (~/.codex/config.toml, auth.json)
    ↓
启动 proxy (8317 端口)
    ↓
✅ 完成，重启 Codex App
```

---

## 依赖

- Node.js (macOS: `brew install node`, Linux: `apt install nodejs`)
- curl

---

## 常见问题

### Q: curl 下载失败？
**A:** 检查网络，确认 GitHub raw 链接能访问

### Q: Node 没装？
**A:** 安装前会自动检查，提示安装命令

### Q: 重复安装会怎样？
**A:** 自动停止旧进程、备份配置、覆盖安装，安全

---

## 工作原理

```
用户电脑                    GitHub                     本地
  │                          │                          │
  │── curl ──install.sh───→  │                          │
  │     │                   │── zhipu-proxy.js ───────→ │
  │     │                   │── codex-glm-proxy.sh ──→ │
  │     │                   │                          │
  │←─ 运行 install.sh ──────│                          │
  │                          │                          │
  │── 安装到 ~/.codex/ ─────→│                          │
  │── 启动 proxy (8317) ────→│                          │
```

---

## License

MIT