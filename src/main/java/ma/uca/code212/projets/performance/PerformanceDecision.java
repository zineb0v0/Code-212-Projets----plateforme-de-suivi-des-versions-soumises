package ma.uca.code212.projets.performance;

import java.time.Instant;

public record PerformanceDecision(
        String version,
        String revision,
        String metric,
        double observedValueMillis,
        double thresholdMillis,
        int totalRequests,
        int successfulRequests,
        int errors,
        double errorRate,
        double meanLatencyMillis,
        double p95LatencyMillis,
        long observationDurationMillis,
        long minimumRequests,
        long requiredObservationDurationMillis,
        String decision,
        Instant timestamp) {
}
