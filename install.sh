#!/bin/bash
# Codex GLM Proxy 一键安装脚本
# 支持重复安装和其他电脑使用

set -e  # 遇到错误立即退出

# 颜色输出
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
RED='\033[0;31m'
NC='\033[0m'

log_info() { echo -e "${GREEN}[INFO]${NC} $1"; }
log_warn() { echo -e "${YELLOW}[WARN]${NC} $1"; }
log_error() { echo -e "${RED}[ERROR]${NC} $1"; }

# 配置
PROXY_PORT=8317
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROXY_SCRIPT="$SCRIPT_DIR/zhipu-proxy.js"
CODEX_HOME="$HOME/.codex"
PID_FILE="/tmp/zhipu-proxy.pid"
LOG_FILE="/tmp/zhipu-proxy.log"

# 检查参数
if [ $# -lt 1 ]; then
  echo "用法: $0 <api-key> [--skip-start]"
  echo "示例: $0 sk-xxxxx"
  echo "      $0 sk-xxxxx --skip-start  # 仅配置，不启动"
  exit 1
fi

GLM_API_KEY="$1"
SKIP_START=false

if [ "$2" = "--skip-start" ]; then
  SKIP_START=true
  log_warn "跳过启动步骤，仅配置文件"
fi

# 验证 key 格式（智谱 key 格式：sk-xxxxx.xxxxxx）
if [[ ! "$GLM_API_KEY" =~ ^sk-[a-zA-Z0-9]+\.[a-zA-Z0-9]+$ ]]; then
  log_warn "API key 格式可能不正确（应该是 sk-xxxxx.xxxxxx），继续安装..."
fi

# 1. 检查依赖
log_info "检查依赖..."
if ! command -v node &> /dev/null; then
  log_error "未安装 node，请先安装: brew install node"
  exit 1
fi
log_info "Node 版本: $(node --version)"

# 2. 停止旧进程
log_info "停止旧的 proxy 进程..."
if [ -f "$PID_FILE" ]; then
  OLD_PID=$(cat "$PID_FILE")
  if ps -p "$OLD_PID" &> /dev/null; then
    kill "$OLD_PID" 2>/dev/null || true
    sleep 1
    if ps -p "$OLD_PID" &> /dev/null; then
      kill -9 "$OLD_PID" 2>/dev/null || true
    fi
    log_info "已停止旧进程 (PID: $OLD_PID)"
  fi
  rm -f "$PID_FILE"
fi

# 检查端口占用
if lsof -i :"$PROXY_PORT" &> /dev/null; then
  log_warn "端口 $PROXY_PORT 被占用，尝试停止占用进程..."
  lsof -ti :"$PROXY_PORT" | xargs kill -9 2>/dev/null || true
  sleep 1
fi

# 3. 安装 proxy 脚本
log_info "安装 proxy 脚本..."
if [ ! -f "$PROXY_SCRIPT" ]; then
  log_error "找不到 zhipu-proxy.js，请确保脚本和 install.sh 在同一目录"
  exit 1
fi
mkdir -p "$CODEX_HOME"
cp "$PROXY_SCRIPT" "$CODEX_HOME/zhipu-proxy.js"
chmod +x "$CODEX_HOME/zhipu-proxy.js"
log_info "Proxy 脚本已安装到: $CODEX_HOME/zhipu-proxy.js"

# 4. 配置 Codex
log_info "配置 Codex..."

# 备份旧配置
if [ -f "$CODEX_HOME/config.toml" ]; then
  cp "$CODEX_HOME/config.toml" "$CODEX_HOME/config.toml.backup.$(date +%Y%m%d%H%M%S)"
  log_warn "已备份旧配置: config.toml.backup.$(date +%Y%m%d%H%M%S)"
fi

cat > "$CODEX_HOME/config.toml" <<EOF
model_provider = "custom"
model = "glm-5.1"
model_reasoning_effort = "medium"
disable_response_storage = true

[model_providers]
[model_providers.custom]
name = "zhipu_glm_via_proxy"
base_url = "http://127.0.0.1:$PROXY_PORT/v1"
wire_api = "responses"
requires_openai_auth = true
EOF

cat > "$CODEX_HOME/auth.json" <<EOF
{"OPENAI_API_KEY": "$GLM_API_KEY"}
EOF

log_info "Codex 配置完成"

# 5. 启动 proxy
if [ "$SKIP_START" = false ]; then
  log_info "启动 proxy 服务..."
  nohup node "$CODEX_HOME/zhipu-proxy.js" > "$LOG_FILE" 2>&1 &
  NEW_PID=$!
  echo "$NEW_PID" > "$PID_FILE"

  sleep 2

  # 检查是否启动成功
  if ! ps -p "$NEW_PID" &> /dev/null; then
    log_error "Proxy 启动失败，查看日志: cat $LOG_FILE"
    exit 1
  fi

  # 检查端口
  if ! lsof -i :"$PROXY_PORT" &> /dev/null; then
    log_error "Proxy 未监听端口 $PROXY_PORT，查看日志: cat $LOG_FILE"
    exit 1
  fi

  log_info "✅ Proxy 启动成功 (PID: $NEW_PID, 端口: $PROXY_PORT)"

  # 测试连接
  log_info "测试连接..."
  TEST_RESPONSE=$(curl -s --connect-timeout 5 http://127.0.0.1:"$PROXY_PORT"/v1/models)
  if echo "$TEST_RESPONSE" | grep -q "glm-5.1"; then
    log_info "✅ 连接测试成功"
  else
    log_warn "连接测试失败，请检查配置"
  fi
else
  log_info "跳过启动步骤"
fi

# 6. 完成
echo
log_info "========================================="
log_info "✅ 安装完成！"
log_info "========================================="
echo
echo "下一步："
echo "1. 重启 Codex App（完全退出后重新打开）"
echo "2. 在 Codex 中发送消息测试"
echo
echo "管理命令："
echo "  查看状态: $0 status"
echo "  停止服务: $0 stop"
echo "  重启服务: $0 restart"
echo "  查看日志: tail -f $LOG_FILE"
echo