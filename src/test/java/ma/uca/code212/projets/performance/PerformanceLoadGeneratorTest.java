package ma.uca.code212.projets.performance;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertTrue;

import com.sun.net.httpserver.HttpServer;
import java.net.InetSocketAddress;
import java.net.URI;
import java.nio.charset.StandardCharsets;
import java.time.Duration;
import java.util.concurrent.atomic.AtomicInteger;
import java.util.concurrent.Executors;
import org.junit.jupiter.api.Test;

class PerformanceLoadGeneratorTest {
    @Test
    void sendsTheConfiguredRequestCountAndRecordsHttpFailures() throws Exception {
        var requests = new AtomicInteger();
        var activeRequests = new AtomicInteger();
        var maximumConcurrency = new AtomicInteger();
        var serverExecutor = Executors.newFixedThreadPool(3);
        var server = HttpServer.create(new InetSocketAddress("127.0.0.1", 0), 0);
        server.setExecutor(serverExecutor);
        server.createContext("/health", exchange -> {
            var active = activeRequests.incrementAndGet();
            maximumConcurrency.accumulateAndGet(active, Math::max);
            var requestNumber = requests.incrementAndGet();
            var healthy = requestNumber % 4 != 0;
            try {
                try {
                    Thread.sleep(20);
                } catch (InterruptedException interrupted) {
                    Thread.currentThread().interrupt();
                }
                var body = healthy
                        ? "{\"status\":\"UP\",\"version\":\"stable\",\"variant\":\"stable\"}"
                        : "{\"status\":\"DOWN\",\"version\":\"stable\",\"variant\":\"stable\"}";
                var bytes = body.getBytes(StandardCharsets.UTF_8);
                exchange.sendResponseHeaders(healthy ? 200 : 503, bytes.length);
                try (var output = exchange.getResponseBody()) {
                    output.write(bytes);
                }
            } finally {
                activeRequests.decrementAndGet();
                exchange.close();
            }
        });
        server.start();
        try {
            var endpoint = URI.create("http://127.0.0.1:" + server.getAddress().getPort() + "/health");
            var metrics = new PerformanceLoadGenerator().measure(
                    endpoint, "stable", "test-revision", 12, 3, 120, Duration.ofSeconds(2));

            assertEquals(12, requests.get());
            assertEquals(12, metrics.totalRequests());
            assertEquals(9, metrics.successfulRequests());
            assertEquals(3, metrics.errors());
            assertEquals(0.25, metrics.errorRate(), 0.000001);
            assertTrue(metrics.p95LatencyMillis() >= 0);
            assertEquals(120, metrics.observationDurationMillis());
            assertTrue(maximumConcurrency.get() > 1, "configured worker concurrency must be exercised");
            assertTrue(maximumConcurrency.get() <= 3, "active requests must not exceed configured concurrency");
        } finally {
            server.stop(0);
            serverExecutor.shutdownNow();
        }
    }
}
