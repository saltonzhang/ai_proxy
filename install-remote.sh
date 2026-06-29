#!/bin/bash
# Codex GLM Proxy 联网安装脚本
# 用法: curl -fsSL https://raw.githubusercontent.com/你的用户名/codex-glm-proxy/main/install-remote.sh | bash -s -- sk-你的key

set -e

GREEN='\033[0;32m'
YELLOW='\033[1;33m'
RED='\033[0;31m'
NC='\033[0m'

log_info() { echo -e "${GREEN}[INFO]${NC} $1"; }
log_error() { echo -e "${RED}[ERROR]${NC} $1"; }

# GitHub 配置
GITHUB_USER="saltonzhang"
GITHUB_REPO="ai_proxy"
GITHUB_BRANCH="main"
BASE_URL="https://raw.githubusercontent.com/$GITHUB_USER/$GITHUB_REPO/$GITHUB_BRANCH"

# 本地安装目录
INSTALL_DIR="$HOME/.codex-glm-proxy"

# 检查参数
if [ -z "$1" ]; then
  echo "用法: curl -fsSL <url> | bash -s -- <api-key>"
  echo "示例: curl -fsSL $BASE_URL/install-remote.sh | bash -s -- sk-xxxxx"
  exit 1
fi

GLM_API_KEY="$1"

# 1. 创建安装目录
log_info "创建安装目录: $INSTALL_DIR"
mkdir -p "$INSTALL_DIR"
cd "$INSTALL_DIR"

# 2. 下载文件
log_info "下载文件..."

FILES=(
  "zhipu-proxy.js"
  "install.sh"
  "codex-glm-proxy.sh"
  "README.md"
)

for file in "${FILES[@]}"; do
  log_info "  下载 $file..."
  if ! curl -fsSL -o "$file" "$BASE_URL/$file"; then
    log_error "下载失败: $file"
    exit 1
  fi
done

# 3. 设置权限
chmod +x install.sh codex-glm-proxy.sh

log_info "下载完成"

# 4. 运行本地安装脚本
log_info "开始本地安装..."
./install.sh "$GLM_API_KEY"