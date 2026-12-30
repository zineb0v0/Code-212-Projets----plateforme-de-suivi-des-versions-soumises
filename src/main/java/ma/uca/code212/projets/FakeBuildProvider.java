package ma.uca.code212.projets;

import com.sun.net.httpserver.HttpServer;
import java.io.IOException;
import java.net.InetSocketAddress;
import java.nio.charset.StandardCharsets;

/** Small HTTP provider used only by tests. */
final class FakeBuildProvider {
    static HttpServer start() throws IOException {
        var server = HttpServer.create(new InetSocketAddress("localhost", 0), 0);
        server.createContext("/builds/7", exchange -> {
            var body = ("{"
//                    + "\"commit\":\"" + "a".repeat(40) + "\","
                    + "\"buildNumber\":7,"
                    + "\"passed\":true"
                    + "}").getBytes(StandardCharsets.UTF_8);
            exchange.getResponseHeaders().set("Content-Type", "application/json");
            exchange.sendResponseHeaders(200, body.length);
            try (var out = exchange.getResponseBody()) {
                out.write(body);
            }
        });
        server.start();
        return server;
    }
}