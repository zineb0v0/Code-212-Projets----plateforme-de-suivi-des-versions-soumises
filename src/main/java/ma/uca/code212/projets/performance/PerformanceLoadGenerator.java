package ma.uca.code212.projets.performance;

import java.io.IOException;
import java.net.URI;
import java.net.http.HttpClient;
import java.net.http.HttpRequest;
import java.net.http.HttpResponse;
import java.time.Duration;
import com.fasterxml.jackson.databind.ObjectMapper;
import java.util.ArrayList;
import java.util.Comparator;
import java.util.List;
import java.util.concurrent.Callable;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.Executors;
import java.util.concurrent.Future;

/** Fixed-count, fixed-concurrency, paced GET workload used by the local C05 experiment. */
public final class PerformanceLoadGenerator {
    private final HttpClient client;

    public PerformanceLoadGenerator() {
        this(HttpClient.newBuilder().connectTimeout(Duration.ofSeconds(3)).build());
    }

    public static void main(String[] args) throws Exception {
        if (args.length != 7) {
            throw new IllegalArgumentException("Expected endpoint, version, revision, requests, concurrency, duration-ms, timeout-seconds");
        }
        var metrics = new PerformanceLoadGenerator().measure(
                URI.create(args[0]), args[1], args[2], Integer.parseInt(args[3]), Integer.parseInt(args[4]),
                Long.parseLong(args[5]), Duration.ofSeconds(Long.parseLong(args[6])));
        System.out.println(new ObjectMapper().writeValueAsString(metrics));
    }

    PerformanceLoadGenerator(HttpClient client) {
        this.client = client;
    }

    public PerformanceMetrics measure(
            URI endpoint,
            String version,
            String revision,
            int requestCount,
            int concurrency,
            long observationDurationMillis,
            Duration requestTimeout) throws InterruptedException {
        if (requestCount < 1 || concurrency < 1 || requestCount % concurrency != 0
                || observationDurationMillis < 1 || requestTimeout.isNegative() || requestTimeout.isZero()) {
            throw new IllegalArgumentException("Requests must be positive and divisible by concurrency; durations must be positive");
        }

        var requestsPerWorker = requestCount / concurrency;
        var intervalMillis = observationDurationMillis / requestsPerWorker;
        var startNanos = System.nanoTime();
        var latencies = java.util.Collections.synchronizedList(new ArrayList<Long>(requestCount));
        var successful = new java.util.concurrent.atomic.AtomicInteger();
        var errors = new java.util.concurrent.atomic.AtomicInteger();
        ExecutorService workers = Executors.newFixedThreadPool(concurrency);
        try {
            List<Future<?>> tasks = new ArrayList<>(concurrency);
            for (int worker = 0; worker < concurrency; worker++) {
                tasks.add(workers.submit((Callable<Void>) () -> {
                    for (int requestIndex = 0; requestIndex < requestsPerWorker; requestIndex++) {
                        sleepUntil(startNanos + Duration.ofMillis(intervalMillis * requestIndex).toNanos());
                        var began = System.nanoTime();
                        try {
                            var request = HttpRequest.newBuilder(endpoint).timeout(requestTimeout).GET().build();
                            var response = client.send(request, HttpResponse.BodyHandlers.ofString());
                            var body = response.body();
                            var expectedVersion = body.contains("\"version\":\"" + version + "\"");
                            var isHealthy = body.contains("\"status\":\"UP\"");
                            var expectedVariant = body.contains("\"variant\":\"" + version + "\"");
                            if (response.statusCode() == 200 && expectedVersion && expectedVariant && isHealthy) {
                                successful.incrementAndGet();
                            } else {
                                errors.incrementAndGet();
                            }
                        } catch (IOException exception) {
                            errors.incrementAndGet();
                        }
                        latencies.add(System.nanoTime() - began);
                    }
                    return null;
                }));
            }
            for (Future<?> task : tasks) {
                try {
                    task.get();
                } catch (java.util.concurrent.ExecutionException exception) {
                    errors.incrementAndGet();
                }
            }
            sleepUntil(startNanos + Duration.ofMillis(observationDurationMillis).toNanos());
        } finally {
            workers.shutdownNow();
        }

        var durationMillis = observationDurationMillis;
        var values = latencies.stream().sorted(Comparator.naturalOrder()).toList();
        var total = successful.get() + errors.get();
        var mean = values.stream().mapToLong(Long::longValue).average().orElse(0) / 1_000_000d;
        var p95Index = values.isEmpty() ? 0 : (int) Math.ceil(values.size() * 0.95) - 1;
        var p95 = values.isEmpty() ? 0 : values.get(p95Index) / 1_000_000d;
        return new PerformanceMetrics(version, revision, total, successful.get(), errors.get(),
                total == 0 ? 0 : (double) errors.get() / total, mean, p95, durationMillis);
    }

    private static void sleepUntil(long deadlineNanos) throws InterruptedException {
        while (true) {
            var remaining = deadlineNanos - System.nanoTime();
            if (remaining <= 0) {
                return;
            }
            var millis = remaining / 1_000_000;
            var nanos = (int) (remaining % 1_000_000);
            Thread.sleep(millis, nanos);
        }
    }
}
