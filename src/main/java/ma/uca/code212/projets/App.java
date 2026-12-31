package ma.uca.code212.projets;

import com.sun.net.httpserver.HttpServer;
import java.io.IOException;
import java.net.InetSocketAddress;
import java.nio.charset.StandardCharsets;
import java.util.concurrent.Executors;

public final class App {
    public static void main(String[] args) throws IOException {
        var port = Integer.parseInt(setting("APP_PORT", "8080"));
        var version = setting("APP_VERSION", "unknown");
        var variant = setting("APP_VARIANT", version);
        var responseDelayMillis = positiveLongSetting("APP_RESPONSE_DELAY_MS", 0);
        var imageDigest = setting("APP_IMAGE_DIGEST", "unreported");
        var imageReference = setting("APP_IMAGE_REFERENCE", "unreported");
        var deploymentRevision = setting("APP_DEPLOYMENT_REVISION", "unreported");
        var processId = ProcessHandle.current().pid();
        var server = HttpServer.create(new InetSocketAddress("0.0.0.0", port), 0);
        server.setExecutor(Executors.newFixedThreadPool(16));
        server.createContext("/health", exchange -> {
            if (responseDelayMillis > 0) {
                try {
                    Thread.sleep(responseDelayMillis);
                } catch (InterruptedException interrupted) {
                    Thread.currentThread().interrupt();
                    exchange.sendResponseHeaders(503, -1);
                    exchange.close();
                    return;
                }
            }
            var body = ("{\"status\":\"UP\","
                    + "\"version\":\"" + version + "\","
                    + "\"variant\":\"" + variant + "\","
                    + "\"responseDelayMillis\":" + responseDelayMillis + ","
                    + "\"imageDigest\":\"" + imageDigest + "\","
                    + "\"imageReference\":\"" + imageReference + "\","
                    + "\"deploymentRevision\":\"" + deploymentRevision + "\","
                    + "\"processId\":" + processId + "}")
                    .getBytes(StandardCharsets.UTF_8);
            exchange.getResponseHeaders().set("Content-Type", "application/json");
            exchange.sendResponseHeaders(200, body.length);
            try (var out = exchange.getResponseBody()) {
                out.write(body);
            }
        });
        server.start();
        System.out.printf("Listening on %d version=%s variant=%s responseDelayMillis=%d imageDigest=%s deploymentRevision=%s%n",
                port, version, variant, responseDelayMillis, imageDigest, deploymentRevision);
    }

    private static String setting(String name, String fallback) {
        var value = System.getenv(name);
        return value == null || value.isBlank() ? fallback : value;
    }

    private static long positiveLongSetting(String name, long fallback) {
        var value = setting(name, Long.toString(fallback));
        var parsed = Long.parseLong(value);
        if (parsed < 0) {
            throw new IllegalArgumentException(name + " must not be negative");
        }
        return parsed;
    }
}
