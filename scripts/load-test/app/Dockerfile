# Multi-stage Dockerfile optimized for AWS Graviton (ARM64)
# Build stage
FROM --platform=$BUILDPLATFORM golang:1.22-alpine AS builder

WORKDIR /app

# Install git and ca-certificates
RUN apk add --no-cache git ca-certificates

COPY go.mod go.sum* ./
RUN go mod download || true

COPY . .

ARG TARGETOS=linux
ARG TARGETARCH=arm64

RUN CGO_ENABLED=0 GOOS=${TARGETOS} GOARCH=${TARGETARCH} go build \
    -ldflags="-w -s" \
    -o stats-service main.go

# Minimal runtime stage
FROM alpine:3.19

RUN apk add --no-cache curl ca-certificates tzdata

WORKDIR /app
COPY --from=builder /app/stats-service /app/stats-service

EXPOSE 8080

USER 10001:10001

ENTRYPOINT ["/app/stats-service"]
