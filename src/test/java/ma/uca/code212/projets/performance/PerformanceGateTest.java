package ma.uca.code212.projets.performance;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertThrows;

import org.junit.jupiter.api.Test;

class PerformanceGateTest {
    private static final double MAX_P95 = 250;
    private static final int MIN_REQUESTS = 120;
    private static final long OBSERVATION_MILLIS = 10_000;

    @Test
    void acceptsStableMetricsAtTheThreshold() {
        var decision = PerformanceGate.evaluate(metrics(120, 0, 250, 10_000), MAX_P95, MIN_REQUESTS, OBSERVATION_MILLIS);
        assertEquals("ACCEPTED", decision.decision());
    }

    @Test
    void rejectsDegradedMetricsAboveTheThreshold() {
        var decision = PerformanceGate.evaluate(metrics(120, 0, 355, 10_000), MAX_P95, MIN_REQUESTS, OBSERVATION_MILLIS);
        assertEquals("REJECTED", decision.decision());
    }

    @Test
    void rejectsAnyObservedRequestErrors() {
        var decision = PerformanceGate.evaluate(metrics(120, 1, 20, 10_000), MAX_P95, MIN_REQUESTS, OBSERVATION_MILLIS);
        assertEquals("REJECTED", decision.decision());
        assertEquals(1d / 120, decision.errorRate(), 0.000001);
    }

    @Test
    void returnsInsufficientDataWhenRequestMinimumIsMissed() {
        var decision = PerformanceGate.evaluate(metrics(119, 0, 20, 10_000), MAX_P95, MIN_REQUESTS, OBSERVATION_MILLIS);
        assertEquals("INSUFFICIENT_DATA", decision.decision());
    }

    @Test
    void returnsInsufficientDataWhenObservationWindowIsShort() {
        var decision = PerformanceGate.evaluate(metrics(120, 0, 20, 9_999), MAX_P95, MIN_REQUESTS, OBSERVATION_MILLIS);
        assertEquals("INSUFFICIENT_DATA", decision.decision());
    }

    @Test
    void rejectsInvalidGateConfiguration() {
        assertThrows(IllegalArgumentException.class,
                () -> PerformanceGate.evaluate(metrics(120, 0, 20, 10_000), MAX_P95, 0, OBSERVATION_MILLIS));
    }

    private static PerformanceMetrics metrics(int total, int errors, double p95, long duration) {
        return new PerformanceMetrics("stable", "test-revision", total, total - errors, errors,
                total == 0 ? 0 : (double) errors / total, 20, p95, duration);
    }
}
