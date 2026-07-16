FROM node:24.18.0-alpine
RUN addgroup -S appgroup && adduser -S appuser -G appgroup
USER appuser
HEALTHCHECK CMD node -e "process.exit(0)"