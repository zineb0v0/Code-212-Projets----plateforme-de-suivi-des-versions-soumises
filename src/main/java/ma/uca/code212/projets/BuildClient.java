package ma.uca.code212.projets;

import com.fasterxml.jackson.databind.ObjectMapper;
import java.io.IOException;
import java.net.URI;
import java.net.http.HttpClient;
import java.net.http.HttpRequest;
import java.net.http.HttpResponse;

/** Consumer adapter: reads a build result over HTTP. */
public final class BuildClient {
    private final HttpClient http = HttpClient.newHttpClient();
    private final ObjectMapper json = new ObjectMapper();
    private final String baseUrl;

    public BuildClient(String baseUrl) {
        this.baseUrl = baseUrl;
    }

    public BuildResult fetch(int buildNumber) throws IOException, InterruptedException {
        var request = HttpRequest.newBuilder(URI.create(baseUrl + "/builds/" + buildNumber)).GET().build();
        var response = http.send(request, HttpResponse.BodyHandlers.ofString());
        if (response.statusCode() != 200) {
            throw new IOException("Build service answered " + response.statusCode());
        }
        var body = json.readTree(response.body());
        if (!body.path("commit").isTextual() || !body.path("buildNumber").isInt()
                || !body.path("passed").isBoolean()) {
            throw new IOException("Incomplete build result");
        }
        return new BuildResult(body.get("commit").asText(),
                body.get("buildNumber").asInt(), body.get("passed").asBoolean());
    }
}
