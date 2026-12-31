package ma.uca.code212.projets.performance;

import java.time.Instant;

public final class PerformanceGate {
    public static final String METRIC = "p95LatencyMillis";

    private PerformanceGate() {
    }

    public static PerformanceDecision evaluate(
            PerformanceMetrics metrics,
            double maximumP95Millis,
            int minimumRequests,
            long requiredObservationDurationMillis) {
        if (maximumP95Millis < 0 || minimumRequests < 1 || requiredObservationDurationMillis < 1) {
            throw new IllegalArgumentException("Gate limits must be positive (P95 may be zero)");
        }

        var enoughRequests = metrics.totalRequests() >= minimumRequests;
        var enoughTime = metrics.observationDurationMillis() >= requiredObservationDurationMillis;
        var decision = !enoughRequests || !enoughTime
                ? "INSUFFICIENT_DATA"
                : metrics.errors() > 0 || metrics.p95LatencyMillis() > maximumP95Millis
                    ? "REJECTED"
                    : "ACCEPTED";

        return new PerformanceDecision(
                metrics.version(), metrics.revision(), METRIC, metrics.p95LatencyMillis(), maximumP95Millis,
                metrics.totalRequests(), metrics.successfulRequests(), metrics.errors(), metrics.errorRate(),
                metrics.meanLatencyMillis(), metrics.p95LatencyMillis(), metrics.observationDurationMillis(),
                minimumRequests, requiredObservationDurationMillis, decision, Instant.now());
    }
}
