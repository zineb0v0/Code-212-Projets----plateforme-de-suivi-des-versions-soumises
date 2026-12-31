package ma.uca.code212.projets.performance;

import com.fasterxml.jackson.databind.json.JsonMapper;
import com.fasterxml.jackson.databind.SerializationFeature;

public final class PerformanceGateCli {
    private PerformanceGateCli() {
    }

    public static void main(String[] args) throws Exception {
        if (args.length != 11) {
            throw new IllegalArgumentException("Expected version revision total successful errors mean-p95 duration max-p95 min-requests required-duration");
        }
        var total = Integer.parseInt(args[2]);
        var successful = Integer.parseInt(args[3]);
        var errors = Integer.parseInt(args[4]);
        var metrics = new PerformanceMetrics(args[0], args[1], total, successful, errors,
                total == 0 ? 0 : (double) errors / total, Double.parseDouble(args[5]), Double.parseDouble(args[6]),
                Long.parseLong(args[7]));
        var decision = PerformanceGate.evaluate(metrics, Double.parseDouble(args[8]), Integer.parseInt(args[9]),
                Long.parseLong(args[10]));
        var mapper = JsonMapper.builder().findAndAddModules().build();
        mapper.disable(SerializationFeature.WRITE_DATES_AS_TIMESTAMPS);
        System.out.println(mapper.writeValueAsString(decision));
    }
}
