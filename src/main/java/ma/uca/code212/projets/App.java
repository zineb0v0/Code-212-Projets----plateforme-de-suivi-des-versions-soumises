package ma.uca.code212.projets;

import com.sun.net.httpserver.HttpServer;
import java.io.IOException;
import java.net.InetSocketAddress;
import java.nio.charset.StandardCharsets;

public final class App {
    public static void main(String[] args) throws IOException {
        var port = Integer.parseInt(setting("APP_PORT", "8080"));
        var version = setting("APP_VERSION", "unknown");
        var imageDigest = setting("APP_IMAGE_DIGEST", "unreported");
        var imageReference = setting("APP_IMAGE_REFERENCE", "unreported");
        var deploymentRevision = setting("APP_DEPLOYMENT_REVISION", "unreported");
        var processId = ProcessHandle.current().pid();
        var server = HttpServer.create(new InetSocketAddress("0.0.0.0", port), 0);
        server.createContext("/health", exchange -> {
            var body = ("{\"status\":\"UP\","
                    + "\"version\":\"" + version + "\","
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
        System.out.printf("Listening on %d version=%s imageDigest=%s deploymentRevision=%s%n",
                port, version, imageDigest, deploymentRevision);
    }

    private static String setting(String name, String fallback) {
        var value = System.getenv(name);
        return value == null || value.isBlank() ? fallback : value;
    }
}
