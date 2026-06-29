#!/bin/bash
# Codex GLM Proxy 状态检查脚本

PROXY_PORT=8317
PID_FILE="/tmp/zhipu-proxy.pid"
LOG_FILE="/tmp/zhipu-proxy.log"
PROXY_SCRIPT="$HOME/.codex/zhipu-proxy.js"
CODEX_CONFIG="$HOME/.codex/config.toml"
CODEX_AUTH="$HOME/.codex/auth.json"

GREEN='\033[0;32m'
YELLOW='\033[1;33m'
RED='\033[0;31m'
NC='\033[0m'

# 命令处理
case "$1" in
  status)
    echo "====== Proxy 状态 ====="
    echo

    # 进程状态
    if [ -f "$PID_FILE" ]; then
      PID=$(cat "$PID_FILE")
      if ps -p "$PID" &> /dev/null; then
        echo -e "${GREEN}✓${NC} Proxy 进程运行中 (PID: $PID)"
        ps -p "$PID" -o pid,etime,command
      else
        echo -e "${RED}✗${NC} PID 文件存在但进程已死"
        rm -f "$PID_FILE"
      fi
    else
      echo -e "${RED}✗${NC} Proxy 未运行（无 PID 文件）"
    fi
    echo

    # 端口状态
    if lsof -i :"$PROXY_PORT" &> /dev/null; then
      echo -e "${GREEN}✓${NC} 端口 $PROXY_PORT 正在监听"
      lsof -i :"$PROXY_PORT" | grep LISTEN
    else
      echo -e "${RED}✗${NC} 端口 $PROXY_PORT 未监听"
    fi
    echo

    # 配置文件
    echo "====== 配置文件 ====="
    if [ -f "$PROXY_SCRIPT" ]; then
      echo -e "${GREEN}✓${NC} Proxy 脚本存在: $PROXY_SCRIPT"
    else
      echo -e "${RED}✗${NC} Proxy 脚本不存在"
    fi

    if [ -f "$CODEX_CONFIG" ]; then
      echo -e "${GREEN}✓${NC} Codex config 存在: $CODEX_CONFIG"
      echo "  base_url: $(grep base_url "$CODEX_CONFIG" | head -1)"
      echo "  model: $(grep '^model =' "$CODEX_CONFIG" | head -1)"
    else
      echo -e "${RED}✗${NC} Codex config 不存在"
    fi

    if [ -f "$CODEX_AUTH" ]; then
      KEY=$(cat "$CODEX_AUTH" | grep -o '"OPENAI_API_KEY":"[^"]*"' | cut -d'"' -f4)
      if [ -n "$KEY" ]; then
        KEY_SHORT="${KEY:0:10}...${KEY: -10}"
        echo -e "${GREEN}✓${NC} Codex auth 存在: $KEY_SHORT"
      else
        echo -e "${YELLOW}⚠${NC} Codex auth 存在但格式可能不对"
      fi
    else
      echo -e "${RED}✗${NC} Codex auth 不存在"
    fi
    echo

    # 最近日志
    echo "====== 最近日志 (最后 10 行) ====="
    if [ -f "$LOG_FILE" ]; then
      tail -10 "$LOG_FILE"
    else
      echo "日志文件不存在"
    fi
    ;;

  stop)
    echo "停止 Proxy 服务..."
    if [ -f "$PID_FILE" ]; then
      PID=$(cat "$PID_FILE")
      if ps -p "$PID" &> /dev/null; then
        kill "$PID" 2>/dev/null || true
        sleep 1
        if ps -p "$PID" &> /dev/null; then
          kill -9 "$PID" 2>/dev/null || true
        fi
        echo -e "${GREEN}✓${NC} 已停止 (PID: $PID)"
      else
        echo "进程已不存在"
      fi
      rm -f "$PID_FILE"
    fi

    # 清理端口
    lsof -ti :"$PROXY_PORT" | xargs kill -9 2>/dev/null || true
    echo "已清理端口 $PROXY_PORT"
    ;;

  restart)
    echo "重启 Proxy 服务..."
    $0 stop
    sleep 1

    if [ -f "$PROXY_SCRIPT" ]; then
      nohup node "$PROXY_SCRIPT" > "$LOG_FILE" 2>&1 &
      NEW_PID=$!
      echo "$NEW_PID" > "$PID_FILE"

      sleep 2
      if ps -p "$NEW_PID" &> /dev/null && lsof -i :"$PROXY_PORT" &> /dev/null; then
        echo -e "${GREEN}✓${NC} 重启成功 (PID: $NEW_PID)"
      else
        echo -e "${RED}✗${NC} 重启失败，查看日志: tail -f $LOG_FILE"
      fi
    else
      echo -e "${RED}✗${NC} Proxy 脚本不存在: $PROXY_SCRIPT"
    fi
    ;;

  logs)
    echo "====== Proxy 日志 ====="
    if [ -f "$LOG_FILE" ]; then
      tail -f "$LOG_FILE"
    else
      echo "日志文件不存在: $LOG_FILE"
    fi
    ;;

  test)
    echo "====== 测试连接 ====="
    echo "1. 测试 /v1/models..."
    curl -s --connect-timeout 5 http://127.0.0.1:"$PROXY_PORT"/v1/models | head -20
    echo
    echo

    echo "2. 测试非流式请求..."
    curl -s --connect-timeout 10 --max-time 30 -X POST http://127.0.0.1:"$PROXY_PORT"/v1/responses \
      -H "Content-Type: application/json" \
      -H "Authorization: Bearer $(cat "$CODEX_AUTH" 2>/dev/null | grep -oP '"OPENAI_API_KEY":"\K[^"]+' || echo '')" \
      -d '{"model":"glm-5.1","input":"say hi","stream":false}' | head -50
    echo
    ;;

  *)
    echo "Codex GLM Proxy 管理脚本"
    echo
    echo "用法: $0 <command>"
    echo
    echo "命令:"
    echo "  status  - 查看状态"
    echo "  stop    - 停止服务"
    echo "  restart - 重启服务"
    echo "  logs    - 查看实时日志"
    echo "  test    - 测试连接"
    echo
    echo "安装: ./install.sh <api-key>"
    ;;
esac