# Stage 1: Build stage
FROM node:20-alpine AS builder

WORKDIR /app

# The project uses pnpm (see "packageManager" in package.json and
# pnpm-lock.yaml); package-lock.json is a stale leftover and out of sync.
RUN corepack enable

# Copy package files (patches/ is referenced by pnpm.patchedDependencies)
COPY package.json pnpm-lock.yaml ./
COPY patches ./patches

# Install all dependencies, including devDependencies (vite, esbuild,
# typescript, tailwind) which are required for the build
RUN pnpm install --frozen-lockfile

# Copy source code
COPY . .

# Build the application: vite emits the client into dist/, esbuild emits
# the server as dist/index.js (see "build" script and vite.config.ts)
RUN pnpm run build

# server/index.ts serves static files from dist/public in production, so
# stage the client output there, keeping the server bundle at dist/index.js
RUN mkdir -p dist/public && \
    for f in dist/*; do \
        if [ "$f" != "dist/index.js" ] && [ "$f" != "dist/public" ]; then \
            mv "$f" dist/public/; \
        fi; \
    done

# Stage 2: Runtime stage
FROM node:20-alpine

WORKDIR /app

ENV NODE_ENV=production
ENV PORT=3000

# Install dumb-init for proper signal handling
RUN apk add --no-cache dumb-init

# Create non-root user
RUN addgroup -g 1001 -S nodejs && \
    adduser -S nodejs -u 1001

# Install only production dependencies
RUN corepack enable
COPY package.json pnpm-lock.yaml ./
COPY patches ./patches
RUN pnpm install --prod --frozen-lockfile

# Copy built application from builder
COPY --from=builder --chown=nodejs:nodejs /app/dist ./dist

# Switch to non-root user
USER nodejs

# Expose port (server/index.ts listens on $PORT, default 3000)
EXPOSE 3000

# Health check
HEALTHCHECK --interval=30s --timeout=10s --start-period=5s --retries=3 \
    CMD node -e "require('http').get('http://localhost:3000/', (r) => process.exit(r.statusCode === 200 ? 0 : 1)).on('error', () => process.exit(1))"

# Use dumb-init to handle signals properly
ENTRYPOINT ["dumb-init", "--"]

# Start application (same entrypoint as the "start" script)
CMD ["node", "dist/index.js"]
