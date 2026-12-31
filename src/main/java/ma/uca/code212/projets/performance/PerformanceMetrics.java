package ma.uca.code212.projets.performance;

public record PerformanceMetrics(
        String version,
        String revision,
        int totalRequests,
        int successfulRequests,
        int errors,
        double errorRate,
        double meanLatencyMillis,
        double p95LatencyMillis,
        long observationDurationMillis) {

    public PerformanceMetrics {
        if (totalRequests < 0 || successfulRequests < 0 || errors < 0
                || successfulRequests + errors != totalRequests) {
            throw new IllegalArgumentException("Request counts must be non-negative and add up to totalRequests");
        }
        if (observationDurationMillis < 0) {
            throw new IllegalArgumentException("Observation duration must not be negative");
        }
    }
}
