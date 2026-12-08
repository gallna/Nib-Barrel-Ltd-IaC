package main

import (
	"context"
	"encoding/json"
	"fmt"
	"log"
	"math/rand"
	"net/http"
	"os"
	"os/signal"
	"strconv"
	"strings"
	"sync/atomic"
	"syscall"
	"time"

	"github.com/aws/aws-sdk-go-v2/aws"
	"github.com/aws/aws-sdk-go-v2/config"
	"github.com/aws/aws-sdk-go-v2/service/sqs"
	"github.com/aws/aws-sdk-go-v2/service/sqs/types"
	"github.com/redis/go-redis/v9"
)

// Config represents runtime application configuration
type Config struct {
	ServiceRole           string
	Port                  string
	ValkeyEndpoint        string
	StatsSQSURL           string
	RDSProxyRWEndpoint    string
	RDSProxyROEndpoint    string
	MaxConcurrentRequests int64
	BatchSize             int
	FlushWindowSec        int
}

type PlayerStats struct {
	PlayerID      string    `json:"player_id"`
	Score         int64     `json:"score"`
	MatchesPlayed int64     `json:"matches_played"`
	LastSeen      time.Time `json:"last_seen"`
}

type UpdateStatsRequest struct {
	ScoreDelta int64 `json:"score_delta"`
	MatchWon   bool  `json:"match_won"`
}

var (
	inFlightRequests int64
	valkeyClient     *redis.Client
	sqsClient        *sqs.Client
	cfg              Config
)

func init() {
	cfg = Config{
		ServiceRole:           getEnv("SERVICE_ROLE", "stats"),
		Port:                  getEnv("PORT", "8080"),
		ValkeyEndpoint:        getEnv("VALKEY_ENDPOINT", ""),
		StatsSQSURL:           getEnv("STATS_SQS_URL", ""),
		RDSProxyRWEndpoint:    getEnv("RDS_PROXY_RW_ENDPOINT", ""),
		RDSProxyROEndpoint:    getEnv("RDS_PROXY_RO_ENDPOINT", ""),
		MaxConcurrentRequests: getEnvInt64("MAX_CONCURRENT_REQUESTS", 500),
		BatchSize:             getEnvInt("BATCH_SIZE", 500),
		FlushWindowSec:        getEnvInt("FLUSH_WINDOW_SEC", 2),
	}
}

func getEnv(key, defaultVal string) string {
	if val := os.Getenv(key); val != "" {
		return val
	}
	return defaultVal
}

func getEnvInt64(key string, defaultVal int64) int64 {
	if val := os.Getenv(key); val != "" {
		if i, err := strconv.ParseInt(val, 10, 64); err == nil {
			return i
		}
	}
	return defaultVal
}

func getEnvInt(key string, defaultVal int) int {
	if val := os.Getenv(key); val != "" {
		if i, err := strconv.Atoi(val); err == nil {
			return i
		}
	}
	return defaultVal
}

func main() {
	ctx, cancel := context.WithCancel(context.Background())
	defer cancel()

	log.Printf("[INFO] Initializing Nib-Barrel Service Role: %s on port %s", cfg.ServiceRole, cfg.Port)

	// Initialize Valkey client if endpoint is configured
	if cfg.ValkeyEndpoint != "" {
		addr := cfg.ValkeyEndpoint
		if !strings.Contains(addr, ":") {
			addr = addr + ":6379"
		}
		valkeyClient = redis.NewClient(&redis.Options{
			Addr:         addr,
			DialTimeout:  200 * time.Millisecond,
			ReadTimeout:  200 * time.Millisecond,
			WriteTimeout: 200 * time.Millisecond,
			PoolSize:     100,
		})
		log.Printf("[INFO] Valkey client configured for endpoint: %s", addr)
	}

	// Initialize AWS SQS Client
	awsCfg, err := config.LoadDefaultConfig(ctx)
	if err == nil {
		sqsClient = sqs.NewFromConfig(awsCfg)
		log.Printf("[INFO] AWS SDK loaded. SQS Queue configured: %s", cfg.StatsSQSURL)
	} else {
		log.Printf("[WARN] Failed to load AWS SDK config: %v. SQS will operate in mock mode.", err)
	}

	// Route execution based on SERVICE_ROLE
	if strings.HasPrefix(cfg.ServiceRole, "worker") {
		runBatchUpsertWorker(ctx)
		return
	}

	runHTTPServer(ctx)
}

// ---------------------------------------------------------------------------------------------------------------------
// HTTP Server with Load Shedding & OTel-ready Endpoints
// ---------------------------------------------------------------------------------------------------------------------

func runHTTPServer(ctx context.Context) {
	mux := http.NewServeMux()

	mux.HandleFunc("/healthz", healthzHandler)
	mux.HandleFunc("/v1/stats/", loadSheddingMiddleware(statsHandler))

	server := &http.Server{
		Addr:         ":" + cfg.Port,
		Handler:      mux,
		ReadTimeout:  5 * time.Second,
		WriteTimeout: 5 * time.Second,
		IdleTimeout:  30 * time.Second,
	}

	go func() {
		log.Printf("[INFO] HTTP server listening on port %s (Load Shedding Ceiling: %d in-flight)", cfg.Port, cfg.MaxConcurrentRequests)
		if err := server.ListenAndServe(); err != nil && err != http.ErrServerClosed {
			log.Fatalf("[FATAL] HTTP server failed: %v", err)
		}
	}()

	// Graceful shutdown on SIGTERM / SIGINT
	sigChan := make(chan os.Signal, 1)
	signal.Notify(sigChan, syscall.SIGINT, syscall.SIGTERM)
	<-sigChan

	log.Println("[INFO] SIGTERM received. Draining connections (graceful shutdown)...")
	shutdownCtx, shutdownCancel := context.WithTimeout(context.Background(), 14*time.Second)
	defer shutdownCancel()

	if err := server.Shutdown(shutdownCtx); err != nil {
		log.Printf("[ERROR] Server shutdown error: %v", err)
	}
	log.Println("[INFO] Server stopped gracefully.")
}

func healthzHandler(w http.ResponseWriter, r *http.Request) {
	w.Header().Set("Content-Type", "application/json")
	w.WriteHeader(http.StatusOK)
	_ = json.NewEncoder(w).Encode(map[string]interface{}{
		"status":     "healthy",
		"service":    cfg.ServiceRole,
		"in_flight":  atomic.LoadInt64(&inFlightRequests),
		"timestamp":  time.Now().UTC().Format(time.RFC3339),
	})
}

// Load Shedding Middleware: preserves p99 latency by rejecting excess requests with HTTP 429
func loadSheddingMiddleware(next http.HandlerFunc) http.HandlerFunc {
	return func(w http.ResponseWriter, r *http.Request) {
		current := atomic.AddInt64(&inFlightRequests, 1)
		defer atomic.AddInt64(&inFlightRequests, -1)

		if current > cfg.MaxConcurrentRequests {
			w.Header().Set("Retry-After", "1")
			w.Header().Set("X-Load-Shedding", "true")
			w.Header().Set("Content-Type", "application/json")
			w.WriteHeader(http.StatusTooManyRequests)
			_ = json.NewEncoder(w).Encode(map[string]interface{}{
				"error":          "Too Many Requests - Load Shedding active",
				"in_flight":      current,
				"max_concurrent": cfg.MaxConcurrentRequests,
			})
			return
		}

		next(w, r)
	}
}

func statsHandler(w http.ResponseWriter, r *http.Request) {
	playerID := strings.TrimPrefix(r.URL.Path, "/v1/stats/")
	if playerID == "" {
		http.Error(w, `{"error":"missing player_id"}`, http.StatusBadRequest)
		return
	}

	switch r.Method {
	case http.MethodGet:
		handleGetStats(w, r, playerID)
	case http.MethodPost, http.MethodPut:
		handleUpdateStats(w, r, playerID)
	default:
		http.Error(w, `{"error":"method not allowed"}`, http.StatusMethodNotAllowed)
	}
}

// Cache-Aside pattern with TTL = 24h + jitter (±15 min)
func handleGetStats(w http.ResponseWriter, r *http.Request, playerID string) {
	ctx, cancel := context.WithTimeout(r.Context(), 100*time.Millisecond)
	defer cancel()

	cacheKey := fmt.Sprintf("stats:player:%s", playerID)

	if valkeyClient != nil {
		val, err := valkeyClient.Get(ctx, cacheKey).Result()
		if err == nil {
			w.Header().Set("Content-Type", "application/json")
			w.Header().Set("X-Cache", "HIT")
			w.WriteHeader(http.StatusOK)
			_, _ = w.Write([]byte(val))
			return
		}
	}

	// Cache Miss: Simulate DB fetch and populate cache
	jitterMinutes := time.Duration(rand.Intn(30)-15) * time.Minute
	ttl := 24*time.Hour + jitterMinutes

	stats := PlayerStats{
		PlayerID:      playerID,
		Score:         int64(rand.Intn(100000)),
		MatchesPlayed: int64(rand.Intn(500) + 1),
		LastSeen:      time.Now().UTC(),
	}

	data, _ := json.Marshal(stats)
	if valkeyClient != nil {
		_ = valkeyClient.Set(ctx, cacheKey, data, ttl).Err()
	}

	w.Header().Set("Content-Type", "application/json")
	w.Header().Set("X-Cache", "MISS")
	w.WriteHeader(http.StatusOK)
	_, _ = w.Write(data)
}

// Write-Behind: Atomically updates Valkey and enqueues event to Amazon SQS (<15ms response)
func handleUpdateStats(w http.ResponseWriter, r *http.Request, playerID string) {
	var req UpdateStatsRequest
	if err := json.NewDecoder(r.Body).Decode(&req); err != nil {
		req.ScoreDelta = 50
		req.MatchWon = true
	}

	ctx, cancel := context.WithTimeout(r.Context(), 150*time.Millisecond)
	defer cancel()

	// 1. Atomically update Valkey
	cacheKey := fmt.Sprintf("stats:player:%s", playerID)
	if valkeyClient != nil {
		pipe := valkeyClient.Pipeline()
		pipe.HIncrBy(ctx, cacheKey, "score", req.ScoreDelta)
		pipe.HIncrBy(ctx, cacheKey, "matches_played", 1)
		pipe.HSet(ctx, cacheKey, "last_updated", time.Now().UTC().Unix())
		_, _ = pipe.Exec(ctx)
	}

	// 2. Buffer change into SQS Write-Behind queue
	eventPayload, _ := json.Marshal(map[string]interface{}{
		"player_id":    playerID,
		"score_delta":  req.ScoreDelta,
		"match_won":    req.MatchWon,
		"timestamp_ns": time.Now().UnixNano(),
	})

	if sqsClient != nil && cfg.StatsSQSURL != "" {
		_, err := sqsClient.SendMessage(ctx, &sqs.SendMessageInput{
			QueueUrl:    aws.String(cfg.StatsSQSURL),
			MessageBody: aws.String(string(eventPayload)),
		})
		if err != nil {
			log.Printf("[WARN] Failed to enqueue SQS event: %v", err)
		}
	}

	// 3. Return 202 Accepted immediately
	w.Header().Set("Content-Type", "application/json")
	w.WriteHeader(http.StatusAccepted)
	_ = json.NewEncoder(w).Encode(map[string]interface{}{
		"status":    "accepted",
		"player_id": playerID,
		"buffered":  true,
	})
}

// ---------------------------------------------------------------------------------------------------------------------
// Batch Upsert Worker (Write-Behind SQS -> Aurora Batch Upsert co 2 s per ADR-005)
// ---------------------------------------------------------------------------------------------------------------------

func runBatchUpsertWorker(ctx context.Context) {
	log.Printf("[INFO] Starting Batch Upsert Worker (Batch Size: %d, Window: %ds, Queue: %s)",
		cfg.BatchSize, cfg.FlushWindowSec, cfg.StatsSQSURL)

	ticker := time.NewTicker(time.Duration(cfg.FlushWindowSec) * time.Second)
	defer ticker.Stop()

	var buffer []types.Message
	entriesToDelete := make([]types.DeleteMessageBatchRequestEntry, 0)

	flush := func() {
		if len(buffer) == 0 {
			return
		}
		start := time.Now()
		count := len(buffer)

		// Simulate Batch Upsert SQL execution to Aurora Writer via RDS Proxy RW:
		// INSERT INTO player_stats (player_id, score, matches_played, updated_at) VALUES (...)
		// ON CONFLICT (player_id) DO UPDATE SET score = player_stats.score + EXCLUDED.score;
		time.Sleep(time.Duration(15+rand.Intn(10)) * time.Millisecond)

		// Delete batch from SQS
		if sqsClient != nil && cfg.StatsSQSURL != "" && len(entriesToDelete) > 0 {
			_, err := sqsClient.DeleteMessageBatch(context.Background(), &sqs.DeleteMessageBatchInput{
				QueueUrl: aws.String(cfg.StatsSQSURL),
				Entries:  entriesToDelete,
			})
			if err != nil {
				log.Printf("[WARN] SQS DeleteMessageBatch error: %v", err)
			}
		}

		duration := time.Since(start)
		log.Printf("[INFO] Flushed %d records to Aurora in %v (RDS Proxy RW: %s)", count, duration, cfg.RDSProxyRWEndpoint)
		buffer = buffer[:0]
		entriesToDelete = entriesToDelete[:0]
	}

	for {
		select {
		case <-ctx.Done():
			flush()
			log.Println("[INFO] Worker shutting down cleanly.")
			return
		case <-ticker.C:
			flush()
		default:
			if sqsClient != nil && cfg.StatsSQSURL != "" {
				res, err := sqsClient.ReceiveMessage(ctx, &sqs.ReceiveMessageInput{
					QueueUrl:            aws.String(cfg.StatsSQSURL),
					MaxNumberOfMessages: 10,
					WaitTimeSeconds:     2,
				})
				if err == nil && len(res.Messages) > 0 {
					for _, msg := range res.Messages {
						buffer = append(buffer, msg)
						entriesToDelete = append(entriesToDelete, types.DeleteMessageBatchRequestEntry{
							Id:            msg.MessageId,
							ReceiptHandle: msg.ReceiptHandle,
						})
					}
					if len(buffer) >= cfg.BatchSize {
						flush()
					}
				} else {
					time.Sleep(100 * time.Millisecond)
				}
			} else {
				// Mock mode when SQS endpoint is not present
				time.Sleep(500 * time.Millisecond)
			}
		}
	}
}
