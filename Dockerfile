# Multi-stage build for efficient container size
FROM node:26-alpine AS builder

ARG VERSION="unknown"
ARG COMMIT_SHA="unknown"
ARG BUILD_DATE="unknown"

WORKDIR /app

COPY package*.json ./

# Install dependencies using Docker build secret for GitHub Packages auth
RUN --mount=type=secret,id=npmrc,target=/root/.npmrc npm ci --ignore-scripts

COPY . .

RUN npm run build

# Prune dev dependencies in builder stage (must happen here while npmrc secret is available)
RUN --mount=type=secret,id=npmrc,target=/root/.npmrc npm prune --omit=dev

# Production stage
FROM node:26-alpine AS production

# Pull patched busybox (1.38.0-r13+) for CVE-2026-124747, CVE-2026-38753,
# CVE-2026-38755 and CVE-2025-60876; the node:26-alpine base still ships 1.38.0-r9
RUN apk upgrade --no-cache busybox busybox-binsh

RUN addgroup -g 1001 -S unitrends && \
    adduser -S unitrends -u 1001 -G unitrends

WORKDIR /app

COPY package*.json ./
COPY --from=builder /app/dist ./dist
COPY --from=builder /app/node_modules ./node_modules

RUN npm cache clean --force

RUN mkdir -p /app/logs && chown -R unitrends:unitrends /app

USER unitrends

EXPOSE 8080

HEALTHCHECK --interval=30s --timeout=10s --start-period=5s --retries=3 \
  CMD wget --no-verbose --tries=1 --spider http://localhost:8080/health || exit 1

ENV NODE_ENV=production
ENV MCP_TRANSPORT=http
ENV MCP_HTTP_PORT=8080
# All interfaces inside the container. Startup still fails closed unless
# CONDUIT_S2S_SECRET is a real secret. MCP_ALLOW_INSECURE_DEV=1 does not
# honor this address; that bypass listens on 127.0.0.1 only.
ENV MCP_HTTP_HOST=0.0.0.0
# Default to env mode for backward compatibility; set to 'gateway' for hosted deployment.
# The Compose gateway service does not inject UNITRENDS_* credentials.
ENV AUTH_MODE=env

CMD ["node", "dist/index.js"]

ARG VERSION="unknown"
ARG COMMIT_SHA="unknown"
ARG BUILD_DATE="unknown"

LABEL maintainer="engineering@wyre.ai"
LABEL version="${VERSION}"
LABEL description="Unitrends MCP Server - Model Context Protocol server for Unitrends Backup"
LABEL org.opencontainers.image.title="unitrends-mcp"
LABEL org.opencontainers.image.description="Model Context Protocol server for Unitrends Backup"
LABEL org.opencontainers.image.version="${VERSION}"
LABEL org.opencontainers.image.created="${BUILD_DATE}"
LABEL org.opencontainers.image.revision="${COMMIT_SHA}"
LABEL org.opencontainers.image.source="https://github.com/WYRE-AI/unitrends-mcp"
LABEL org.opencontainers.image.documentation="https://github.com/WYRE-AI/unitrends-mcp/blob/main/README.md"
LABEL org.opencontainers.image.url="https://github.com/WYRE-AI/unitrends-mcp/pkgs/container/unitrends-mcp"
LABEL org.opencontainers.image.vendor="Wyre Technology"
LABEL org.opencontainers.image.licenses="Apache-2.0"
LABEL io.modelcontextprotocol.server.name="io.github.WYRE-AI/unitrends-mcp"
