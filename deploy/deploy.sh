#!/usr/bin/env bash
# 本地执行：构建 linux/amd64 镜像 -> SSH 传到服务器 -> docker compose 启动
# 用法（仓库根目录，Windows 请在 Git Bash 中运行）：
#   ./deploy/deploy.sh
# 可用环境变量覆盖：SERVER=oci REMOTE_DIR=trade-journal ./deploy/deploy.sh
set -euo pipefail

cd "$(dirname "$0")/.."                       # 切到仓库根目录

SERVER="${SERVER:-oci}"                       # ~/.ssh/config 中的 Host 别名
REMOTE_DIR="${REMOTE_DIR:-trade-journal}"     # 相对服务器用户 home 目录
IMAGE="trade-journal"

# 用 git commit 短哈希做版本号，未提交的改动加 -dirty
TAG="$(git rev-parse --short HEAD)"
if ! git diff --quiet || ! git diff --cached --quiet; then
  TAG="${TAG}-dirty"
  echo "!! 工作区有未提交的改动，镜像标记为 ${TAG}"
fi

echo ">> [1/5] 检查服务器 ${SERVER}:${REMOTE_DIR}"
ssh "${SERVER}" "mkdir -p ${REMOTE_DIR}/data && test -f ${REMOTE_DIR}/.env" || {
  echo "!! 服务器上缺少 ${REMOTE_DIR}/.env，请先按 deploy/.env.example 创建"; exit 1; }

echo ">> [2/5] 构建镜像 ${IMAGE}:${TAG} (linux/amd64)"
docker buildx build --platform linux/amd64 -t "${IMAGE}:${TAG}" --load .

echo ">> [3/5] 传输镜像（压缩后约 100~200MB）"
docker save "${IMAGE}:${TAG}" | gzip | ssh "${SERVER}" 'gunzip | docker load'

echo ">> [4/5] 同步 compose 文件"
scp deploy/docker-compose.prod.yml "${SERVER}:${REMOTE_DIR}/docker-compose.yml"

echo ">> [5/5] 切换到 ${TAG} 并重启"
ssh "${SERVER}" "set -e
  cd ${REMOTE_DIR}
  docker tag ${IMAGE}:${TAG} ${IMAGE}:latest
  docker compose up -d
  docker image prune -f >/dev/null
  docker compose ps"

echo ">> 部署完成：${IMAGE}:${TAG}"
